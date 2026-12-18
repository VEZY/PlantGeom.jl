# A vertex is bound to the carrier at u, then to one of its leaflets at v.
# Leaflet 0 denotes the carrier itself. (dx, dy) is the leaflet's rest vector
# in units of leaf length and width. (w, h) are transverse and normal offsets.
struct _CompoundBindings
    carrier::Float64
    vertices::Vector{NTuple{7,Float64}}
end

struct _CompoundPrototype{R<:RefMesh,D<:NamedTuple} <: AbstractParametricPrototype
    ref_mesh::R
    bindings::_CompoundBindings
    defaults::D
end

_prototype_aliases(::_CompoundPrototype) = (
    bend=(:LeafBend,), twist=(:LeafTwist,),
    leaflet_bend=(:LeafletBend,), leaflet_twist=(:LeafletTwist,),
)
_prototype_metadata(::_CompoundPrototype) = (
    bend="Carrier tip angle in degrees", twist="Carrier twist in degrees",
    leaflet_bend="Local bend in degrees, scalar or one per leaflet in layout order",
    leaflet_twist="Local twist in degrees, scalar or one per leaflet in layout order",
)

# Only the layout differs. Palmate leaflets share one point at the petiole tip.
function _compound_layout(name)
    if name === :pinnate
        return 0.72, [(0.25, 0.12, 0.50, 0.106), (0.50, 0.14, 0.47, 0.117),
                      (0.75, 0.16, 0.40, 0.105), (1.0, 0.28, 0.0, 0.120)]
    elseif name === :palmate
        return 0.40, [(1.0, 0.16, 0.50, 0.077), (1.0, 0.45, 0.32, 0.090),
                      (1.0, 0.60, 0.0, 0.098)]
    end
    throw(ArgumentError("Unknown compound leaf shape: $name"))
end

function _compound_number(value)
    value isa Real && isfinite(Float64(value)) ||
        throw(ArgumentError("Compound leaf parameters must be finite numbers"))
    return Float64(value)
end

function _leaflet_layout(default, leaflets)
    if isnothing(leaflets)
        return [(u, dx, sign * dy, w) for (u, dx, dy, w) in default
                for sign in (iszero(dy) ? (1,) : (-1, 1))]
    end
    leaflets isa Union{Tuple,AbstractVector} && !isempty(leaflets) ||
        throw(ArgumentError("Supply a nonempty vector or tuple of leaflet records"))
    layout = NTuple{4,Float64}[]
    for leaf in leaflets
        fields = (:u, :dx, :dy, :halfwidth)
        leaf isa NamedTuple && length(leaf) == 4 && all(k -> haskey(leaf, k), fields) ||
            throw(ArgumentError("Each leaflet needs u, dx, dy and halfwidth"))
        u, dx, dy, w = map(k -> _compound_number(leaf[k]), fields)
        0 <= u <= 1 && w > 0 && !(iszero(dx) && iszero(dy)) ||
            throw(ArgumentError("Require u in [0,1], a nonzero leaflet vector and positive halfwidth"))
        push!(layout, (u, dx, dy, w))
    end
    return layout
end

function _compound_template(name; carrier=nothing, leaflets=nothing)
    default, pairs = _compound_layout(name)
    carrier = _compound_number(something(carrier, default))
    0 < carrier <= 1 || throw(ArgumentError("Carrier must be a length fraction in (0,1]"))
    layout = _leaflet_layout(pairs, leaflets)
    vertices = NTuple{7,Float64}[]
    faces = Face3[]

    # Capped six-sided tubes, including a centre vertex at each end.
    function tube(binding, stations, radius)
        n = length(stations) - 1
        first = length(vertices) + 1
        push!(vertices, binding(0, 0, 0))
        for t in stations, k in 0:5
            r = radius * (1 - 0.45 * t)
            push!(vertices, binding(t, r * cospi(k / 3), r * sinpi(k / 3)))
        end
        push!(vertices, binding(1, 0, 0))
        last = length(vertices)
        for k in 0:5
            a, b = first + 1 + k, first + 1 + mod(k + 1, 6)
            push!(faces, face3(first, b, a), face3(last, a + 6n, b + 6n))
            for i in 1:n
                push!(faces, face3(a, b, b + 6), face3(a, b + 6, a + 6))
                a += 6
                b += 6
            end
        end
        return last
    end
    # Sample the support at every insertion, including irregular user stations.
    stations = sort!(unique(vcat(collect(0:1/16:1), first.(layout))))
    tube((u, w, h) -> (u, 0, 0, 0, 0, w, h), stations, 0.007)
    for (id, (u, dx, dy, halfwidth)) in enumerate(layout)
        bind(v, w, h) = (u, v, id, dx, dy, w, h)
        neck = 0.17
        start = tube((t, w, h) -> bind(neck * t, w, h), (0, 0.5, 1), 0.0035)
        # Share the petiolule end with the base of its blade.
        for i in 1:11
            t = i / 12
            v = neck + (1 - neck) * t
            radius = halfwidth * sinpi(t)^0.9
            push!(vertices, bind(v, -radius, 0.10radius), bind(v, 0, 0),
                  bind(v, radius, 0.10radius))
            if i == 1
                push!(faces, face3(start, start + 1, start + 2), face3(start, start + 2, start + 3))
            else
                for j in (length(vertices) - 5):(length(vertices) - 4)
                    push!(faces, face3(j, j + 3, j + 4), face3(j, j + 4, j + 1))
                end
            end
        end
        push!(vertices, bind(1, 0, 0))
        k = length(vertices)
        push!(faces, face3(k - 3, k, k - 2), face3(k - 2, k, k - 1))
    end
    return _CompoundBindings(carrier, vertices), faces
end

_compound_bindings(name) = first(_compound_template(name)).vertices

# Constant-curvature integration. The circular arc has developed length s.
function _compound_arc(s, angle)
    half = angle / 2
    return s * sinc(half / pi) * SVector(cos(half), 0.0, -sin(half))
end

_leaflet_angle(a::Real, id) = a
_leaflet_angle(a::Tuple, id) = a[Int(id)]

function _compound_points(bindings, p)
    len, width = p.length, p.width
    map(bindings.vertices) do (u, v, id, dx, dy, w, h)
        angle = deg2rad(p.bend * u)
        base = _compound_arc(len * bindings.carrier * u, angle)
        carrier = RotY(angle) * RotX(deg2rad(p.twist * u))
        offset = SVector(0.0, width * w, len * h)
        if !iszero(id)
            x, y = len * dx, width * dy
            local_angle = deg2rad(_leaflet_angle(p.leaflet_bend, id) * v)
            centre = _compound_arc(hypot(x, y) * v, local_angle)
            blade = RotY(local_angle) * RotX(deg2rad(_leaflet_angle(p.leaflet_twist, id) * v))
            offset = RotZ(atan(y, x)) * (centre + blade * offset)
        end
        point3(base + carrier * offset)
    end
end

function _compound_angles(bindings; bend=0, twist=0, leaflet_bend=0, leaflet_twist=0)
    n = Int(last(bindings.vertices)[3])
    function angles(a)
        a isa Real && return _compound_number(a)
        a isa Union{AbstractVector,Tuple} && length(a) == n ||
            throw(ArgumentError("Expected a single angle or one value per leaflet ($n)"))
        return map(_compound_number, Tuple(a))
    end
    return (; bend=_compound_number(bend), twist=_compound_number(twist),
            leaflet_bend=angles(leaflet_bend), leaflet_twist=angles(leaflet_twist))
end

function _compound_params(len, width, angles)
    isfinite(len) && isfinite(width) && len >= 0 && width >= 0 ||
        throw(ArgumentError("Compound leaf dimensions must be finite and nonnegative"))
    return (; length=Float64(len), width=Float64(width), angles...)
end

function _compound_rest(name, bindings, faces, params)
    mesh = _mesh(_compound_points(bindings, params), faces)
    return RefMesh(String(name), mesh, RGB(0.18, 0.52, 0.24))
end

function _compound_reference(name; length=1.0, width=length * (name === :pinnate ? 0.62 : 1.05),
                             carrier=nothing, leaflets=nothing, kwargs...)
    bindings, faces = _compound_template(name; carrier, leaflets)
    params = _compound_params(length, width, _compound_angles(bindings; kwargs...))
    return _compound_rest(name, bindings, faces, params)
end

function _compound_prototype(name; carrier=nothing, leaflets=nothing, kwargs...)
    bindings, faces = _compound_template(name; carrier, leaflets)
    params = _compound_params(1.0, name === :pinnate ? 0.62 : 1.05, _compound_angles(bindings))
    ref = _compound_rest(name, bindings, faces, params)
    return _CompoundPrototype(ref, bindings, _compound_angles(bindings; kwargs...))
end

function apply_point_map_to_mesh(bindings::_CompoundBindings, params, mesh)
    return _mesh(_compound_points(bindings, params), GeometryBasics.faces(mesh))
end

function _geometry_from_prototype(
    node, proto::_CompoundPrototype, params, convention::GeometryConvention,
    rot::SMatrix{3,3,Float64,9}, base::SVector{3,Float64},
    len::Float64, width::Float64, thickness::Float64;
    dUp::Real=1.0, dDwn::Real=1.0, warn_missing::Bool=false,
)
    convention.length_axis === :x ||
        throw(ArgumentError("Compound leaves require length along +X"))
    dims = _compound_params(len, width, _compound_angles(proto.bindings; params...))
    return PointMappedGeometry(proto.ref_mesh, proto.bindings;
                               params=dims, transformation=_frame_transform(rot, base))
end
