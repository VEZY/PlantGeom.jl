# A common append-only buffer for groups of small parts in one coordinate system.
const _OrganPoint = GeometryBasics.Point{3,Float64}
const _OrganVector = GeometryBasics.Vec{3,Float64}
const _OrganFace = GeometryBasics.TriangleFace{Int}
const _ORGAN_UP = _OrganVector(0, 0, 1)
const _ORGAN_EAST = _OrganVector(1, 0, 0)

"""
    OrganMeshBuilder()

Accumulate an organ in one local coordinate system. Each call to [`add_tube!`](@ref),
[`add_lamina!`](@ref) or [`add_ellipsoid!`](@ref) appends an independent surface.
Use one builder per material or independently moving part. Choose one length unit
throughout. Angular arguments are in radians, with z pointing up.

Call [`to_geometrybasics`](@ref) to obtain an independent triangular mesh.

```jldoctest
julia> b = OrganMeshBuilder();

julia> rib = add_lamina!(b, (0, 0, 0), 0.0, 0.3, 10.0, 4.0; steps=12);

julia> add_tube!(b, rib, range(0.06, 0.01; length=length(rib)));

julia> leaf = RefMesh("leaf", to_geometrybasics(b));

julia> length(rib)
13
```
"""
struct OrganMeshBuilder
    points::Vector{_OrganPoint}
    faces::Vector{_OrganFace}
end
OrganMeshBuilder() = OrganMeshBuilder(_OrganPoint[], _OrganFace[])

"""
    to_geometrybasics(builder::OrganMeshBuilder)

Take a snapshot of the builder as a `GeometryBasics.Mesh`. Adding more parts to the
builder leaves previous snapshots unchanged. No extra interop package is required.
"""
to_geometrybasics(b::OrganMeshBuilder) = GeometryBasics.Mesh(copy(b.points), copy(b.faces))

function _organ_vector(v)
    length(v) == 3 || throw(DimensionMismatch("Expected three spatial coordinates"))
    p = _OrganVector(v)
    all(isfinite, p) || throw(ArgumentError("Coordinates must be finite"))
    return p
end

function _organ_dimension(x)
    isfinite(x) && x > 0 || throw(ArgumentError("Dimensions must be positive and finite"))
end

_organ_unit(v) = _OrganVector(v) / norm(v)
_organ_radial(a) = _OrganVector(cos(a), sin(a), 0)
_organ_dir(a, b) = cos(b) * _organ_radial(a) + sin(b) * _ORGAN_UP
_organ_perp(d) = cross(d, abs(d[3]) < 0.92 ? _ORGAN_UP : _ORGAN_EAST)

# Connect the new ring only to a preceding ring of the same surface.
function _organ_ring!(m, p, x, y, radius, sides, first)
    at = length(m.points)
    for i in 0:sides-1
        push!(m.points, _OrganPoint(p + radius * (cospi(2i / sides) * x + sinpi(2i / sides) * y)))
        first && continue
        a, b = at + i + 1, at + mod(i + 1, sides) + 1
        push!(m.faces, _OrganFace(a - sides, b - sides, a), _OrganFace(a, b - sides, b))
    end
end

"""
    add_tube!(builder, path, radii; sides=7)
    add_tube!(builder, start, stop, start_radius, end_radius; sides=7)

Append an open circular tube and return the builder. Provide a radius per point
or one number for a uniform tube. These are absolute radii in path units.
A straight segment of zero length leaves the builder unchanged. Longer paths
require distinct consecutive points and a defined tangent at each station.
Use [`extrude_tube_mesh`](@ref) for capped ends or custom frame control.
"""
function add_tube!(m::OrganMeshBuilder, path, radii; sides::Integer=7)
    sides >= 3 || throw(ArgumentError("A tube requires at least three sides"))
    n = length(path)
    n >= 2 || throw(ArgumentError("A tube requires at least two points"))
    if radii isa Real
        _organ_dimension(radii)
    else
        eachindex(path) == eachindex(radii) || throw(DimensionMismatch("One radius per point"))
        foreach(_organ_dimension, radii)
    end
    # Validate the entire path before mutating either array. Keep the two-point
    # case allocation-free for small details such as awns and petioles.
    points = map(_organ_vector, path)
    n == 2 && points[1] == points[2] && return m
    for i in 2:n
        points[i] != points[i-1] || throw(ArgumentError("Repeated tube point at station $i"))
        i > 2 && points[i] == points[i-2] && throw(ArgumentError("Undefined tube tangent"))
    end
    x = _OrganVector(0, 0, 0)
    for i in eachindex(points)
        delta = points[min(i + 1, end)] - points[max(1, i - 1)]
        d = _organ_unit(delta)
        x -= dot(x, d) * d
        norm(x) < 1e-8 && (x = _organ_perp(d))
        x = _organ_unit(x)
        radius = radii isa Real ? radii : radii[i]
        _organ_ring!(m, points[i], x, cross(d, x), radius, sides, i == 1)
    end
    return m
end

add_tube!(m::OrganMeshBuilder, a, b, r1, r2; sides::Integer=7) =
    add_tube!(m, (a, b), (r1, r2); sides)

"""
    add_ellipsoid!(builder, center, axis, len, radius; sides=10, rings=8)

Append a closed ellipsoid of revolution centered on `center` and return the
builder. Its full axial length is `len` and its equatorial radius is `radius`.
Only the direction of the nonzero vector `axis` matters. Each pole is a single
vertex. The surface has `rings - 1` intermediate rings of `sides` vertices.
"""
function add_ellipsoid!(m::OrganMeshBuilder, center, axis, len, radius;
                        sides::Integer=10, rings::Integer=8)
    sides >= 3 || throw(ArgumentError("An ellipsoid requires at least three sides"))
    rings >= 2 || throw(ArgumentError("An ellipsoid requires at least two axial intervals"))
    _organ_dimension(len)
    _organ_dimension(radius)
    p = _organ_vector(center)
    direction = _organ_vector(axis)
    norm(direction) > 0 || throw(ArgumentError("The ellipsoid axis must be nonzero"))
    d = _organ_unit(direction)
    x = _organ_unit(_organ_perp(d))
    y = cross(d, x)
    start = length(m.points)
    for i in 1:rings-1
        c = p - d * (len / 2 * cospi(i / rings))
        _organ_ring!(m, c, x, y, radius * sinpi(i / rings), sides, i == 1)
    end
    last = length(m.points)
    push!(m.points, _OrganPoint(p - d * len / 2), _OrganPoint(p + d * len / 2))
    for k in 0:sides-1
        a, b = k + 1, mod(k + 1, sides) + 1
        push!(m.faces, _OrganFace(last + 1, start + b, start + a),
              _OrganFace(last + 2, last - sides + a, last - sides + b))
    end
    return m
end

function _organ_outline(form::Symbol, t)
    if form === :grass
        return (0.44 + 0.56sinpi(min(1., t * 1.6) * 0.86)) * (1 - t^5)^0.85
    elseif form === :elliptic
        return sinpi(t)^1.11 * (1.09 - 0.25t)
    elseif form === :point
        return sinpi(t)^0.54 * (1.30 - 0.79t)
    elseif form === :oval
        return sinpi(t)^0.75 * (1.09 - 0.25t)
    end
    throw(ArgumentError("Unsupported lamina outline $form"))
end
_organ_outline(form, t) = Float64(form(t))

const _LAMINA_FLOOR = 0.005

function _lamina_area(m, first_face)
    twice = 0.0
    @inbounds for i in first_face:length(m.faces)
        f = m.faces[i]
        a, b, c = m.points[f[1]], m.points[f[2]], m.points[f[3]]
        twice += norm(cross(b - a, c - a))
    end
    return twice / 2
end

# Adjust relative widths w to w + q*(w-floor)*(1-w)/(1-floor).
# For |q| <= 1 this is monotone in w and fixes both the floor and the maximum.
function _fit_lamina_area!(m, rib, widths, peak, chord, first_point, first_face, target)
    area = _lamina_area(m, first_face)
    abs(area - target) <= 1e-8 * target && return
    # Trapezoidal integration gives the exact slope for a flat blade. Reuse
    # the outline buffer for fractional changes at each midrib station.
    mass = slope = 0.0
    for i in eachindex(widths)
        w = max(_LAMINA_FLOOR, widths[i] / peak)
        weight = (w - _LAMINA_FLOOR) * (1 - w) / (1 - _LAMINA_FLOOR)
        widths[i] = weight / w
        factor = i == 1 || i == length(widths) ? 0.5 : 1.0
        mass += factor * w
        slope += factor * weight
    end
    q = 0.0
    derivative = area * slope / mass
    for _ in 1:8
        isfinite(derivative) && derivative > 0 || break
        next_q = clamp(q + (target - area) / derivative, -1.0, 1.0)
        next_q == q && break
        @inbounds for i in eachindex(rib)
            b = widths[i]
            iszero(b) && continue
            scale = (next_q - q) * b / (1 + q * b)
            start = first_point + (i - 1) * chord
            for j in start:start+chord-1
                m.points[j] += scale * (m.points[j] - rib[i])
            end
        end
        updated = _lamina_area(m, first_face)
        abs(updated - target) <= 1e-8 * target && return
        derivative = (updated - area) / (next_q - q)
        area, q = updated, next_q
    end
    throw(ArgumentError("Cannot reach target_area=$target with this sampled outline and width"))
end

"""
    add_lamina!(builder, base, azimuth, elevation, len, width;
                form=:oval, drop=1.0, roll=0.0, sweep=0.0, phase=0.0,
                camber=-0.15, wave=0.05, steps=24, across=4, target_area=nothing)

Append a curved lamina and **return its sampled midrib**, from base to tip.
Its polyline length is `len`. Azimuth starts at +x towards +y. Elevation is
measured above the horizontal. Positive `drop` lowers the final tangent.
`sweep` changes the azimuth, `roll` twists the blade, `camber` displaces its
edges in half-width units, and `wave` controls oscillating twist and margins.
All angles are in radians. A flat straight blade has zero drop, camber and wave.

`form` accepts `:oval`, `:elliptic`, `:point`, `:grass` or a function of
relative arc length in [0, 1] returning nonnegative relative widths. The largest
sampled width before folding is `width`. A 0.5% floor keeps the end strips
triangulable. `steps` counts longitudinal intervals and `across` intervals
per half blade. Textures, growth timing and material are left to the caller.

Set `target_area` to a positive finite one-sided triangle area in squared
length units to adjust the sampled outline without moving the midrib or
changing its nominal maximum width. Relative widths `w` in `[f, 1]` with
`f = 0.005` become `w + q * (w - f) * (1 - w) / (1 - f)` for a single
`q` in `[-1, 1]`. If the target cannot be reached to relative tolerance
`1e-8` in this range, an `ArgumentError` leaves the builder unchanged.
Omit the keyword to keep the original outline.
"""
function add_lamina!(m::OrganMeshBuilder, base, azimuth, elevation, len, width;
                     form=:oval, drop=1., roll=0., sweep=0., phase=0.,
                     camber=-0.15, wave=0.05, steps::Integer=24, across::Integer=4,
                     target_area=nothing)
    steps >= 2 || throw(ArgumentError("Use at least two longitudinal intervals"))
    across >= 1 || throw(ArgumentError("Use at least one interval per half blade"))
    _organ_dimension(len)
    _organ_dimension(width)
    if !isnothing(target_area)
        target_area isa Real && !(target_area isa Bool) ||
            throw(ArgumentError("target_area must be a positive finite number"))
        target_area = Float64(target_area)
        _organ_dimension(target_area)
    end
    all(isfinite, (azimuth, elevation, drop, roll, sweep, phase, camber, wave)) ||
        throw(ArgumentError("Lamina angles and shape coefficients must be finite"))
    p = _organ_vector(base)
    widths = [_organ_outline(form, j / steps) for j in 0:steps]
    all(x -> isfinite(x) && x >= 0, widths) ||
        throw(ArgumentError("Expected finite nonnegative outline widths"))
    normwidth = maximum(widths)
    normwidth > 0 || throw(ArgumentError("The sampled outline must include a positive width"))
    rib = sizehint!(_OrganVector[], steps + 1)
    chord = 2across + 1
    npoints, nfaces = length(m.points), length(m.faces)
    for j in 0:steps
        t = j / steps
        a = azimuth + sweep * sinpi(t / 2)
        b = elevation - drop * t^1.19
        if j > 0
            u = (j - 0.5) / steps
            p += (len / steps) * _organ_dir(azimuth + sweep * sinpi(u / 2), elevation - drop * u^1.19)
        end
        push!(rib, p)
        angle = roll * t + wave * sin(6t + phase)
        side, upper = _organ_radial(a + pi / 2), _organ_dir(a, b + pi / 2)
        x = cos(angle) * side + sin(angle) * upper
        y = cos(angle) * upper - sin(angle) * side
        half = width * 0.5 * max(_LAMINA_FLOOR, widths[j + 1] / normwidth)
        for k in -across:across
            f = k / across
            bend = camber * (form === :grass ? 1 - t : 1.)
            z = bend * abs(f)^1.5 + wave * sin(24t + phase + f) * abs(f)^3
            push!(m.points, _OrganPoint(p + half * (f * x + z * y)))
            (j == 0 || k == -across) && continue
            i = length(m.points)
            push!(m.faces, _OrganFace(i - chord - 1, i - 1, i - chord),
                  _OrganFace(i - chord, i - 1, i))
        end
    end
    if !isnothing(target_area)
        try
            _fit_lamina_area!(m, rib, widths, normwidth, chord, npoints + 1, nfaces + 1, target_area)
        catch
            resize!(m.points, npoints)
            resize!(m.faces, nfaces)
            rethrow()
        end
    end
    return rib
end
