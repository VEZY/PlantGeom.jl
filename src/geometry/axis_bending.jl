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

"""
    axis_interval_volumes(points; sections, width, height, section_grid=100)

Volumes (m³) of the material intervals used by [`bend_axis`](@ref). Stations
exclude the origin. Areas use the bending raster and vary linearly between
stations. The first interval inherits the first cross-section. Multiply
by fresh mass density (kg/m³) to estimate the axial masses, omitting
lateral organs and external loads. These are mechanical section estimates,
not volumes of a display mesh.
"""
function axis_interval_volumes(points; sections, width, height, section_grid=100)
    stations = [_beam_point(p) for p in points]
    n = length(stations)
    n > 0 || throw(ArgumentError("supply at least one nonzero station"))
    section_grid isa Integer && 3 <= section_grid <= typemax(Int) ||
        throw(ArgumentError("section_grid must be an integer of at least three"))
    kinds = sections isa Integer ? fill(sections,n) : collect(sections)
    length(kinds)==n && ndims(kinds)==1 || throw(DimensionMismatch("one section per station"))
    all(k->k isa Integer && !(k isa Bool) && 1<=k<=5,kinds) ||
        throw(ArgumentError("sections must be integers from 1 to 5"))
    w = _beam_values(width,n,:width; positive=true)
    h = _beam_values(height,n,:height; positive=true)
    ds = norm.(diff(vcat([zero(first(stations))],stations)))
    all(d->isfinite(d) && d>0, ds) || throw(ArgumentError("invalid station spacing"))
    a = [_beam_section(kinds[i],w[i],h[i],Int(section_grid)).area for i in 1:n]
    return [ds[i]*(a[max(1,i-1)]+a[i])/2 for i in 1:n]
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
    normal_couple=nothing,
)
    # In gravity mode V and T are the vertical force and horizontal moment
    # in the world frame. Project at the cut, not at the loaded section.
    fixed_gravity = normal_couple !== nothing
    V = M = T = 0.0
    k = length(weight)
    flexion[1] = torsion[1] = 0.0
    for i in length(grid.s):-1:2
        x = grid.s[i]
        base = grid.s[i-1]
        span = x - base
        projection = cos(elevation[i])
        cut = fixed_gravity ? projection : 1.0
        load = fixed_gravity ? 1.0 : projection
        bend = roll = 0.0
        while x > base
            lower = max(base, grid.knots[k])
            h = x - lower
            q = weight[k] * load
            f = (x - base - h / 2) / span
            angle = (1 - f) * twist[i-1] + f * twist[i]
            t = couple[k] * load * cos(angle)
            # The normal component of the offset has a horizontal
            # lever on an inclined interval. It also alters bending.
            local_bending = 0.0
            if fixed_gravity
                t += normal_couple[k] * sin(angle)
                local_bending = sin(elevation[i]) *
                    (couple[k]*sin(angle) - normal_couple[k]*cos(angle))
            end
            # Two-point Gauss quadrature is exact for uniform EI and GJ.
            # u runs from the distal end towards the base of this piece.
            for a in (0.5 - sqrt(3) / 6, 0.5 + sqrt(3) / 6)
                u = a * h
                r = (x - base - u) / span
                EI = (1 - r) * young[i-1] * inertia[i-1] + r * young[i] * inertia[i]
                GJ = (1 - r) * shear[i-1] * polar[i-1] + r * shear[i] * polar[i]
                bend -= (M + cut * (V * u + q * u^2 / 2) + local_bending*u) / EI * (h / 2)
                roll += cut * (T + t * u) / GJ * (h / 2)
            end
            M += cut * (V * h + q * h^2 / 2) + local_bending*h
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

# A fixed vertical bending plane avoids turning a gravitational force
# with the cross section. Use signed in-plane elevation even at a vertical
# tangent. The positive transverse direction is the material right at zero roll.
function _beam_plane(stations; required=true)
    normxy(p) = hypot(p[1],p[2])
    longest = stations[argmax(normxy.(stations))]
    az = iszero(normxy(longest)) ? 0.0 : _beam_azimuth(longest)
    s,c = sincos(az)
    radial = SVector(c,s,0.)
    tol = 1e-10 * maximum(norm,stations)
    previous = 0.
    for p in stations
        x = c*p[1]+s*p[2]
        if abs(c*p[2]-s*p[1]) > tol || x < previous-tol
            required || return nothing
            throw(ArgumentError("gravity mode requires a forward path in one vertical plane"))
        end
        previous = x
    end
    return (;radial,az)
end

function _beam_plane_angles!(elevation,azimuth,points,plane)
    for i in 2:length(points)
        delta = points[i]-points[i-1]
        elevation[i] = atan(delta[3],sum(delta .* plane.radial))
    end
    elevation[1] = elevation[2]
    fill!(azimuth,plane.az)
end

# Rotate material intervals before the first load increment. The callback
# is a tangent-angle profile, not a displacement or a change to the mesh.
function _beam_rest_shape!(grid, plane, profile)
    isnothing(plane) && throw(ArgumentError("rest_elevation requires mode=:gravity"))
    applicable(profile, 0.5) || throw(ArgumentError("rest_elevation must be callable on [0,1]"))
    input = grid.points[1]
    for i in 2:length(grid.s)
        original = grid.points[i]
        delta = original - input
        input = original
        u = (grid.s[i-1] + grid.s[i]) / (2 * last(grid.s))
        offset = _beam_number(profile(u), :rest_elevation)
        elevation = atan(delta[3], sum(delta .* plane.radial)) + offset
        abs(elevation) <= pi/2 ||
            throw(ArgumentError("rest_elevation must keep the unloaded axis forward"))
        s,c = sincos(elevation)
        grid.points[i] = grid.points[i-1] + grid.step * (c*plane.radial + SVector(0.,0.,s))
    end
    return nothing
end

function _beam_plane_deform!(points,plane,elevation,flexion,step)
    for i in 2:length(points)
        a = elevation[i] + atan((flexion[i-1]+flexion[i])/2)
        s,c = sincos(a)
        points[i] = points[i-1] + step*(c*plane.radial + SVector(0.,0.,s))
    end
end

# In the incremental algorithm every weight increment keeps its original
# lever arm. Here all weights act on the current iterate. The integrated
# curvature is a rotation from the *unloaded* path, not an increment.
function _beam_equilibrium!(grid, plane, elevation, azimuth, twist, rest_twist,
        weight, couple, normal_couple, young, shear, J, moments, station_inertia,
        inertia, flexion, torsion, tolerance, maxiter, limit)
    _beam_plane_angles!(elevation, azimuth, grid.points, plane)
    rest = copy(elevation)
    damping = 0.45
    last_error = Inf
    bend_caps = twist_caps = 0
    for iter in 1:maxiter
        for k in eachindex(moments)
            station_inertia[k] = _beam_inertia(moments[k], twist[grid.indices[k]])
        end
        _beam_interpolate!(inertia, station_inertia, grid.weights)
        _beam_balance!(flexion, torsion, grid, elevation, twist, weight, couple,
                       young, inertia, shear, J, normal_couple)
        # flexion is nodal, elevation belongs to the incoming interval.
        # Traverse backwards so the preceding nodal value is still intact.
        for i in length(elevation):-1:2
            flexion[i] = rest[i] - elevation[i] + (flexion[i-1]+flexion[i])/2
        end
        torsion .+= rest_twist .- twist
        db, dt = maximum(abs,flexion), maximum(abs,torsion)
        residual = max(db,dt)
        isfinite(residual) || error("Nonfinite equilibrium residual, check units and section sizes")
        if residual <= tolerance
            for i in 2:length(elevation)
                s,c = sincos(elevation[i])
                grid.points[i] = grid.points[i-1] + grid.step*(c*plane.radial + SVector(0.,0.,s))
            end
            return (; iterations=iter, residual, bending=db, torsion=dt,
                      clipped=(bending=bend_caps, torsion=twist_caps))
        end
        # Limit only the step towards the solution. Never clip the
        # moment balance itself or declare a small damped step converged.
        if residual > 1.1last_error
            damping = max(0.025, damping/2)
        end
        bend_caps += damping*db > limit
        twist_caps += damping*dt > limit
        gain = min(damping, limit/residual)
        elevation .+= gain .* flexion
        elevation[1] = elevation[2]
        twist .+= gain .* torsion
        last_error = residual
    end
    error("Gravity equilibrium failed after $maxiter iterations (angular residual $last_error rad)")
end

"""
    bend_axis(points; sections, width, height, mass, elastic_modulus, shear_modulus,
              mass_right=0, mass_left=0, lever_arm=0, normal_offset=0, lateral_offset=0, initial_twist=0,
              npoints=100, section_grid=100, steps=15, angle_limit=deg2rad(21),
              gravity=9.8, torsion_model=:polar, rest_elevation=nothing,
              tolerance=1e-9, maxiter=500, mode=nothing, solver=nothing)

Bend and twist a cantilever to equilibrium under gravity and bilateral loads.
Supply station coordinates in metres, relative to a fixed base at (0, 0, 0).
**Omit the base**. Each station ends one input interval. Pass plain numbers in
SI units, either a scalar for all stations or one value per station.

For a forward axis in one vertical plane the default calculation re-evaluates
the full weight on each estimated shape. It returns `equilibrium.iterations`
and `equilibrium.residual`, the maximum absolute angular residual in radians
before damping. Failure to reach `tolerance` in `maxiter` iterations throws.
Convergence measures discrete balance and does not imply stability or uniqueness.
Specify `mode=:gravity` to reject paths outside this geometry.

- `sections`: 1 triangle, 2 rectangle, 3 inverted triangle, 4 ellipse, 5 circle.
- `width`, `height`, `lever_arm`: cross-section dimensions and lateral offset (m).
- `mass`, `mass_right`, `mass_left`: interval masses (kg), excluding one another.
- `elastic_modulus`, `shear_modulus`: Young's and shear moduli (Pa).
- `normal_offset`: signed height (m) of both lateral load centroids above
  the axis in the unrolled section. Only supported by `:gravity`.
- `lateral_offset`: signed common transverse shift (m) of the two lateral
  loads towards the positive transverse axis. Only supported by `:gravity`.
- `initial_twist`: absolute material twist (rad).
- `rest_elevation`: optional function of relative arc length `u` in [0,1].
  Its value in radians is **added** to the input tangent elevation at each
  interval midpoint before loading, only in `:gravity` mode. Positive angles
  lift the axis. For a straight input, `u -> -0.2 * min(u / 0.3, 1)`
  bends the first 30% down by a total of 0.2 rad and leaves the rest
  straight. A constant rotates the input inclination. Keep the unloaded
  path forward and resolve short curved regions with enough `npoints`.
- `torsion_model`: `:polar` keeps the historical raster polar moment.
  Use `:saint_venant` for the solid-section [`torsion_constant`](@ref).
  The solid model interpolates the product GJ between stations. The historical
  model interpolates both factors separately. Bending moments of area are
  unchanged. A fitted shear modulus
  may already absorb the effect of using the polar moment.
- `section_grid`: cells across the smaller cross-section dimension.
- `gravity`: downward acceleration (m/s²).
- `angle_limit`: positive bound on iteration updates (rad). The residual
  uses the full rotations before limiting the update.

Mode `:gravity` uses a fixed vertical bending plane. Supply a forward,
coplanar path. The lateral masses are at transverse coordinates
`lateral_offset ± lever_arm` (negative for left). With positive roll, a
positive normal offset moves their centre of mass left. The moment about
the horizontal radial axis for an interval is
`g*(((left-right)*lever_arm - (left+right)*lateral_offset)*cos(roll) + (left+right)*normal_offset*sin(roll))`.
It is accumulated from the free end and projected onto the local tangent
at the cut. In-plane offsets also contribute to the bending moment. Equal
masses in the section midplane cannot amplify root roll. The model omits
out-of-plane bending and explicit warping displacements.

For reproducibility, `mode=:gravity, solver=:incremental` selects the former
gravity scheme. Historical `mode=:balanced` and `mode=:vpalm` retain their
incremental algorithms. Only these legacy calculations use `steps` equal
weight increments and cap each rotation at `angle_limit`. When the mode is
omitted and the path leaves the plane or turns back, a warning identifies
the legacy `:balanced` calculation. Explicit `solver=:equilibrium`, nonzero
offsets and `rest_elevation` require a forward planar path.

Return a named tuple containing `points` and arc coordinates `s` (m), including
the base, `elevation`, `azimuth`, `twist` (rad), and orthonormal `frames` with
tangent, transverse and normal columns. Frame i follows the incoming segment.
The base borrows the first segment direction. `station_indices` maps each
input to its nearest output sample. `clipped` counts capped iteration
updates or legacy load steps. There are exactly `npoints - 1` intervals.

```jldoctest
julia> beam = bend_axis([(1.0, 0.0, 0.0)]; sections=5, width=0.03, height=0.03,
                        mass=0.4, elastic_modulus=2e9, shear_modulus=7e8);

julia> (length(beam.points), beam.s[end], beam.points[end][3] < 0, beam.equilibrium.residual <= 1e-9)
(100, 1.0, true, true)
```
"""
function bend_axis(
    points;
    sections, width, height, mass, elastic_modulus, shear_modulus,
    mass_right=0, mass_left=0, lever_arm=0, normal_offset=0, lateral_offset=0, initial_twist=0,
    npoints=100, section_grid=100, steps=15, angle_limit=deg2rad(21),
    gravity=9.8, mode=nothing, torsion_model=:polar, rest_elevation=nothing,
    solver=nothing, tolerance=1e-9, maxiter=500,
)
    isnothing(mode) || mode in (:balanced,:vpalm,:gravity) ||
        throw(ArgumentError("mode must be :balanced, :vpalm or :gravity"))
    torsion_model in (:polar,:saint_venant) ||
        throw(ArgumentError("torsion_model must be :polar or :saint_venant"))
    isnothing(solver) || solver in (:incremental,:equilibrium) ||
        throw(ArgumentError("Unknown solver $solver"))
    tol = _beam_number(tolerance, :tolerance)
    tol > 0 || throw(DomainError(tol, "tolerance must be positive"))
    maxiter isa Integer && !(maxiter isa Bool) && 1 <= maxiter <= typemax(Int) ||
        throw(ArgumentError("maxiter must be a positive integer"))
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
    offset = _beam_values(normal_offset,count,:normal_offset; signed=true)
    shift = _beam_values(lateral_offset,count,:lateral_offset; signed=true)
    has_offsets = !(all(iszero,offset) && all(iszero,shift))
    # Resolve geometry before loading. A failed equilibrium is always an
    # error, never a request to change models or to return a clipped shape.
    plane = if isnothing(mode)
        strict = solver === :equilibrium || !isnothing(rest_elevation) || has_offsets
        candidate = _beam_plane(stations; required=strict)
        if isnothing(candidate)
            @warn "Axis is outside a forward vertical plane. Using legacy mode=:balanced. " *
                  "Specify mode=:gravity to require equilibrium or mode=:balanced to keep this approximation."
        end
        candidate
    elseif mode === :gravity
        _beam_plane(stations)
    end
    static = isnothing(solver) ? !isnothing(plane) : solver === :equilibrium
    static && isnothing(plane) && throw(ArgumentError("Equilibrium requires mode=:gravity"))
    isnothing(plane) && has_offsets &&
        throw(ArgumentError("lateral_offset and normal_offset require mode=:gravity"))
    grid = _beam_grid(stations, npoints, reference)
    isnothing(rest_elevation) || _beam_rest_shape!(grid, plane, rest_elevation)
    sample(v) = _beam_interpolate!(Vector{Float64}(undef, npoints), v, grid.weights)
    young = sample(_beam_values(elastic_modulus, count, :elastic_modulus; positive=true))
    station_shear = _beam_values(shear_modulus, count, :shear_modulus; positive=true)
    rest_twist = sample(_beam_values(initial_twist, count, :initial_twist; signed=true))
    station_arm = _beam_values(lever_arm, count, :lever_arm)
    arm = sample(station_arm)
    twist = copy(rest_twist)
    moments = [_beam_section(kinds[i], widths[i], heights[i], section_grid) for i in 1:count]
    constants = torsion_model === :polar ? [m.polar for m in moments] :
        torsion_constant.(kinds, widths, heights)
    # Preserve historical interpolation. For solid sections interpolate
    # rigidity itself so that converting the material modulus at each
    # station to preserve GJ also preserves it between stations.
    if torsion_model === :polar
        shear, J = sample(station_shear), sample(constants)
    else
        shear, J = ones(npoints), sample(station_shear .* constants)
    end
    steps = static ? 1 : steps
    linear_mass = (axis_mass .+ right .+ left) ./ grid.lengths ./ steps
    weight = linear_mass .* g
    moment = (left .- right) .* station_arm .- (left .+ right) .* shift
    couple = moment .* g ./ grid.lengths ./ steps
    normal_couple = isnothing(plane) ? nothing :
        (left .+ right) .* offset .* g ./ grid.lengths ./ steps
    # All scratch storage is local to this call so axes can be solved independently.
    station_force, station_torque, station_inertia = ntuple(_ -> zeros(count), 3)
    force, torque, inertia, flexion, torsion, elevation, azimuth =
        ntuple(_ -> zeros(npoints), 7)
    bending_clips = torsion_clips = 0
    info = if static
        _beam_equilibrium!(grid, plane, elevation, azimuth, twist, rest_twist,
            weight, couple, normal_couple, young, shear, J, moments, station_inertia,
            inertia, flexion, torsion, tol, maxiter, limit)
    end
    for _ in 1:(static ? 0 : steps)
        isnothing(plane) ? _beam_angles!(elevation, azimuth, grid.points) :
            _beam_plane_angles!(elevation,azimuth,grid.points,plane)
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
            _beam_torsion!(torsion, torque, grid.step, shear, J)
        else
            _beam_balance!(flexion, torsion, grid, elevation, twist, weight, couple,
                           young, inertia, shear, J, normal_couple)
        end
        bending_clips += _beam_limit!(flexion, limit)
        torsion_clips += _beam_limit!(torsion, limit)
        twist .+= torsion
        if isnothing(plane)
            _beam_deform!(grid.points, elevation, azimuth, flexion, twist, rest_twist,
                          grid.step, reference)
        else
            _beam_plane_deform!(grid.points, plane, elevation, flexion, grid.step)
        end
    end
    isnothing(plane) ? _beam_angles!(elevation, azimuth, grid.points) :
            _beam_plane_angles!(elevation,azimuth,grid.points,plane)
    frames = [SMatrix{3,3,Float64}(RotZYX(azimuth[i], -elevation[i], twist[i]))
              for i in 1:npoints]
    clipped = static ? info.clipped : (bending=bending_clips, torsion=torsion_clips)
    result = (; points=grid.points, s=grid.s, elevation, azimuth, twist, frames,
              station_indices=grid.indices, clipped)
    return static ? (; result..., equilibrium=info) : result
end
