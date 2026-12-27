# Adapted from PalmStudio/XPalm.jl, src/vpalm/biomechanics/complete, 101d03b.
# Copyright (c) 2022 CIRAD and contributors. See LICENSE-XPalm (MIT).

function _beam_number(x, name)
    x isa Real && !(x isa Bool) && isfinite(Float64(x)) ||
        throw(ArgumentError("$name must be a finite real number in SI units"))
    return Float64(x)
end

function _beam_values(input, count, name; positive=false, signed=false)
    values = input isa Real ? fill(input, count) : collect(input)
    length(values) == count && ndims(values) == 1 ||
        throw(DimensionMismatch("$name needs one value per input station"))
    result = Float64[_beam_number(x, name) for x in values]
    if positive
        minimum(result) > 0 || throw(DomainError(input, "$name must be positive"))
    elseif !signed
        minimum(result) >= 0 || throw(DomainError(input, "$name cannot be negative"))
    end
    return result
end

function _beam_point(p)
    length(p) == 3 || throw(DimensionMismatch("axis points need three coordinates"))
    return SVector{3,Float64}(ntuple(i -> _beam_number(p[i], :coordinate), 3))
end

_beam_elevation(d) = atan(d[3], sqrt(d[1]^2 + d[2]^2))
_beam_azimuth(d) = atan(d[2], d[1])

function _beam_angles!(elevation, azimuth, points)
    for i in 2:length(points)
        d = points[i] - points[i-1]
        iszero(d) && throw(ArgumentError("coincident output points, increase npoints"))
        elevation[i] = _beam_elevation(d)
        azimuth[i] = _beam_azimuth(d)
    end
    elevation[1] = elevation[2]
    azimuth[1] = azimuth[2]
end

# The origin inherits the first material properties. Reuse the same weights
# for EI, GJ, torque and loads at each increment.
function _beam_interpolate!(out, values, weights)
    for i in eachindex(out)
        k, f = weights[i]
        out[i] = (1 - f) * values[max(k - 1, 1)] + f * values[k]
    end
    return out
end

function _beam_grid(stations, npoints, reference)
    origin = zero(SVector{3,Float64})
    vectors = diff(vcat([origin], stations))
    lengths = [sqrt(d[1]^2 + d[2]^2 + d[3]^2) for d in vectors]
    all(>(0), lengths) ||
        throw(ArgumentError("omit the origin and use distinct consecutive stations"))
    knots = [0.0; cumsum(lengths)]
    all(isfinite, knots) && all(>(0), diff(knots)) ||
        throw(ArgumentError("station spacing cannot be represented in Float64"))
    step = last(knots) / (npoints - 1)
    s = collect(0:(npoints-1)) .* step
    s[end] = last(knots)
    sample = range(0.0, last(knots); length=npoints)
    indices = [argmin(abs.(sample .- t)) for t in knots[2:end]]
    weights = Vector{Tuple{Int,Float64}}(undef, npoints)
    points = Vector{SVector{3,Float64}}(undef, npoints)
    for i in eachindex(s)
        k = min(searchsortedlast(knots, s[i]), length(stations))
        weights[i] = (k, (s[i] - knots[k]) / (knots[k+1] - knots[k]))
        k = min(searchsortedlast(knots, sample[i]), length(stations))
        f = (sample[i] - knots[k]) / (knots[k+1] - knots[k])
        d = vectors[k]
        if k == 1
            points[i] = f * d
        elseif reference
            # VPalm uses the negative azimuth when interpolating later stations.
            rotation = RotZY(-_beam_azimuth(d), -_beam_elevation(d))
            points[i] = stations[k-1] + rotation * SVector(f * lengths[k], 0.0, 0.0)
        else
            points[i] = stations[k-1] + f * d
        end
    end
    return (; points, s, step, lengths, knots, indices, weights)
end

# Integrate from the free end. VPalm uses a rectangular sum including the
# current node, then subtracts the rotation at the embedded end.
function _beam_flexion!(angles, force, step, modulus, inertia)
    shear = moment = rotation = 0.0
    for i in length(angles):-1:1
        shear += force[i] * step
        moment -= shear * step
        rotation += moment / (modulus[i] * inertia[i]) * step
        angles[i] = rotation
    end
    angles .= first(angles) .- angles
end

function _beam_torsion!(angles, torque, step, modulus, polar)
    rotation = 0.0
    for i in eachindex(angles)
        rotation += torque[i] / (modulus[i] * polar[i]) * step
        angles[i] = rotation
    end
end

# In the historical calculation the sign of the absolute twist selects one
# side. Projected gravity has local vertical component -g cos(elevation).
function _beam_reference_torque(right, left, arm, twist, projection)
    twist > 0 && return -arm * cos(twist + π) * left * projection
    twist < 0 && return -arm * cos(twist) * right * projection
    return 0.0
end

# The input stations delimit mass intervals. Integrate their intersections
# with the computational grid, so no load is lost when a knot falls inside
# a grid cell. V, M and T are the shear, bending moment and internal torque
# at the distal end of the current piece. The free tip carries no end load.
function _beam_balance!(
    flexion, torsion, grid, elevation, twist, weight, couple, young, inertia, shear, polar,
)
    V = M = T = 0.0
    k = length(weight)
    flexion[1] = torsion[1] = 0.0
    for i in length(grid.s):-1:2
        x = grid.s[i]
        base = grid.s[i-1]
        span = x - base
        projection = cos(elevation[i])
        bend = roll = 0.0
        while x > base
            lower = max(base, grid.knots[k])
            h = x - lower
            q = weight[k] * projection
            f = (x - base - h / 2) / span
            angle = (1 - f) * twist[i-1] + f * twist[i]
            t = couple[k] * projection * cos(angle)
            # Two-point Gauss quadrature is exact for uniform EI and GJ.
            # u runs from the distal end towards the base of this piece.
            for a in (0.5 - sqrt(3) / 6, 0.5 + sqrt(3) / 6)
                u = a * h
                r = (x - base - u) / span
                EI = (1 - r) * young[i-1] * inertia[i-1] + r * young[i] * inertia[i]
                GJ = (1 - r) * shear[i-1] * polar[i-1] + r * shear[i] * polar[i]
                bend -= (M + V * u + q * u^2 / 2) / EI * (h / 2)
                roll += (T + t * u) / GJ * (h / 2)
            end
            M += V * h + q * h^2 / 2
            V += q * h
            T += t * h
            x = lower
            x == grid.knots[k] && (k -= 1)
        end
        flexion[i] = bend
        torsion[i] = roll
    end
    # Integrate rotations from the clamp towards the tip.
    for i in 2:length(grid.s)
        flexion[i] += flexion[i-1]
        torsion[i] += torsion[i-1]
    end
end

function _beam_limit!(angles, limit)
    maximum_angle = maximum(abs, angles)
    isfinite(maximum_angle) || throw(ArgumentError("nonfinite rotation, check SI inputs"))
    maximum_angle <= limit && return false
    angles .= clamp.(angles, -limit, limit)
    return true
end

# Rotate the local small-deflection displacement into world coordinates.
# The prescribed material twist changes I, but only its increment from the
# original configuration rotates the bending plane.
function _beam_deform!(points, elevation, azimuth, flexion, twist, rest_twist, step, reference)
    previous = points[1]
    for i in 2:length(points)
        original = points[i]
        local_d = RotYZ(elevation[i], -azimuth[i]) * (original - previous)
        previous = original
        angle = reference ? flexion[i] : (flexion[i-1] + flexion[i]) / 2
        d = SVector(local_d[1], local_d[2], step * angle)
        moved = RotZYX(azimuth[i], -elevation[i], twist[i] - rest_twist[i]) * d
        # Restore arc length on every interval, including the last one.
        points[i] = points[i-1] + step * (moved / norm(moved))
    end
end

"""
    bend_axis(points; sections, width, height, mass, elastic_modulus, shear_modulus,
              mass_right=0, mass_left=0, lever_arm=0, initial_twist=0,
              npoints=100, section_grid=100, steps=15, angle_limit=deg2rad(21),
              gravity=9.8, mode=:balanced)

Bend and twist a cantilever under incremental self-weight and bilateral loads.
Supply station coordinates in metres, relative to a fixed base at (0, 0, 0).
**Omit the base**. Each station ends one input interval. Pass plain numbers in
SI units, either a scalar for all stations or one value per station.

- `sections`: 1 triangle, 2 rectangle, 3 inverted triangle, 4 ellipse, 5 circle.
- `width`, `height`, `lever_arm`: cross-section dimensions and lateral offset (m).
- `mass`, `mass_right`, `mass_left`: interval masses (kg), excluding one another.
- `elastic_modulus`, `shear_modulus`: Young's and shear moduli (Pa).
- `initial_twist`: absolute material twist (rad).
- `section_grid`: cells across the smaller cross-section dimension.
- `steps`: equal increments of loading under downward `gravity` (m/s²).
- `angle_limit`: positive cap on each bending and torsion increment (rad).

Mode `:balanced` distributes interval masses uniformly, projects both lateral
loads on each segment and accumulates the internal torque from the tip.
Mode `:vpalm` reproduces the one-sided torque, projection indices
and initial path interpolation of VPalm in XPalm.jl revision 101d03b.

Return a named tuple containing `points` and arc coordinates `s` (m), including
the base, `elevation`, `azimuth`, `twist` (rad), and orthonormal `frames` with
tangent, transverse and normal columns. Frame i follows the incoming segment.
The base borrows the first segment direction. `station_indices` maps each
input to its nearest output sample. `clipped` counts load steps that hit
the bending or torsion cap. There are exactly `npoints - 1` intervals.

```jldoctest
julia> beam = bend_axis([(1.0, 0.0, 0.0)]; sections=5, width=0.03, height=0.03,
                        mass=0.4, elastic_modulus=2e9, shear_modulus=7e8);

julia> (length(beam.points), beam.s[end], beam.points[end][3] < 0)
(100, 1.0, true)
```
"""
function bend_axis(
    points;
    sections, width, height, mass, elastic_modulus, shear_modulus,
    mass_right=0, mass_left=0, lever_arm=0, initial_twist=0,
    npoints=100, section_grid=100, steps=15, angle_limit=deg2rad(21),
    gravity=9.8, mode=:balanced,
)
    mode === :balanced || mode === :vpalm ||
        throw(ArgumentError("mode must be :balanced or :vpalm"))
    reference = mode === :vpalm
    stations = [_beam_point(p) for p in points]
    count = length(stations)
    count > 0 || throw(ArgumentError("supply at least one nonzero station"))
    for (name, value, lower) in ((:npoints, npoints, 2), (:section_grid, section_grid, 3),
                                  (:steps, steps, 1))
        value isa Integer && !(value isa Bool) && lower <= value <= typemax(Int) ||
            throw(ArgumentError("$name must be an integer of at least $lower"))
    end
    npoints, section_grid, steps = Int(npoints), Int(section_grid), Int(steps)
    reference && npoints < count &&
        throw(ArgumentError("VPalm projection needs at least one sample per station"))
    limit = _beam_number(angle_limit, :angle_limit)
    limit > 0 || throw(DomainError(limit, "angle_limit must be positive"))
    g = _beam_number(gravity, :gravity)
    g >= 0 || throw(DomainError(g, "gravity cannot be negative"))
    kinds = sections isa Integer ? fill(sections, count) : collect(sections)
    length(kinds) == count || throw(DimensionMismatch("expected one section per station"))
    all(k -> k isa Integer && !(k isa Bool) && 1 <= k <= 5, kinds) ||
        throw(ArgumentError("sections must be integers from 1 to 5"))
    widths = _beam_values(width, count, :width; positive=true)
    heights = _beam_values(height, count, :height; positive=true)
    axis_mass = _beam_values(mass, count, :mass)
    right = _beam_values(mass_right, count, :mass_right)
    left = _beam_values(mass_left, count, :mass_left)
    grid = _beam_grid(stations, npoints, reference)
    sample(v) = _beam_interpolate!(Vector{Float64}(undef, npoints), v, grid.weights)
    young = sample(_beam_values(elastic_modulus, count, :elastic_modulus; positive=true))
    shear = sample(_beam_values(shear_modulus, count, :shear_modulus; positive=true))
    rest_twist = sample(_beam_values(initial_twist, count, :initial_twist; signed=true))
    station_arm = _beam_values(lever_arm, count, :lever_arm)
    arm = sample(station_arm)
    twist = copy(rest_twist)
    moments = [_beam_section(kinds[i], widths[i], heights[i], section_grid) for i in 1:count]
    polar = sample([m.polar for m in moments])
    linear_mass = (axis_mass .+ right .+ left) ./ grid.lengths ./ steps
    weight = linear_mass .* g
    couple = (left .- right) .* station_arm .* g ./ grid.lengths ./ steps
    # All scratch storage is local to this call so axes can be solved independently.
    station_force, station_torque, station_inertia = ntuple(_ -> zeros(count), 3)
    force, torque, inertia, flexion, torsion, elevation, azimuth =
        ntuple(_ -> zeros(npoints), 7)
    bending_clips = torsion_clips = 0
    for _ in 1:steps
        _beam_angles!(elevation, azimuth, grid.points)
        for k in 1:count
            i = grid.indices[k]
            station_inertia[k] = _beam_inertia(moments[k], twist[i])
            if reference
                station_force[k] = linear_mass[k] * cos(elevation[i]) * g
                # The historical torque uses the first 'count' directions.
                projection = g * cos(elevation[k]) / steps
                station_torque[k] = _beam_reference_torque(
                    right[k], left[k], arm[i], twist[i], projection,
                )
            end
        end
        _beam_interpolate!(inertia, station_inertia, grid.weights)
        if reference
            _beam_interpolate!(force, station_force, grid.weights)
            _beam_interpolate!(torque, station_torque, grid.weights)
            _beam_flexion!(flexion, force, grid.step, young, inertia)
            _beam_torsion!(torsion, torque, grid.step, shear, polar)
        else
            _beam_balance!(flexion, torsion, grid, elevation, twist, weight, couple,
                           young, inertia, shear, polar)
        end
        bending_clips += _beam_limit!(flexion, limit)
        torsion_clips += _beam_limit!(torsion, limit)
        twist .+= torsion
        _beam_deform!(grid.points, elevation, azimuth, flexion, twist, rest_twist,
                      grid.step, reference)
    end
    _beam_angles!(elevation, azimuth, grid.points)
    frames = [SMatrix{3,3,Float64}(RotZYX(azimuth[i], -elevation[i], twist[i]))
              for i in 1:npoints]
    clipped = (bending=bending_clips, torsion=torsion_clips)
    return (; points=grid.points, s=grid.s, elevation, azimuth, twist, frames,
            station_indices=grid.indices, clipped)
end
