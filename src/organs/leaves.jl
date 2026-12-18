# The template is a material grid, with u = distance along the midrib / length.
# Its local +X, +Y and +Z are the insertion tangent, width and upper face.
const _LEAF_SEGMENTS = 48

struct _LeafPrototype{R<:RefMesh,D<:NamedTuple,G} <: AbstractParametricPrototype
    ref_mesh::R
    defaults::D
    guide::G
end

_prototype_aliases(::_LeafPrototype) = (
    bend=(:LeafBend,), twist=(:LeafTwist,), rest_bend=(:LeafRestBend,),
    load=(:LeafLoad,), rigidity=(:LeafRigidity,),
)

_prototype_metadata(::_LeafPrototype) = (
    bend="Prescribed tip angle in degrees, positive towards local -Z",
    twist="Progressive rotation around the midrib in degrees",
    rest_bend="Unloaded tip angle in degrees, positive towards local -Z",
    load="Uniform weight per unit midrib length along world -Z",
    rigidity="Flexural rigidity EI in force times length squared",
)

# Illustrative outlines, independent of the historical drawing collection.
# Each row contains both margins and a midrib vertex. The two single endpoints
# avoid the collapsed triangles of a rectangular grid pinched into a leaf.
function _leaf_grid(name::Symbol)
    name in (:cereal, :broadleaf, :lobed) || throw(ArgumentError("Unknown leaf shape: $name"))
    n = _LEAF_SEGMENTS
    widths = map(1:n-1) do i
        u = i / n
        name === :cereal && return u^0.24 * (1 - u)^0.8
        sinpi(u)^0.8 * (name === :lobed ? 0.65 - 0.35cospi(10u) : 1.0)
    end
    widths ./= maximum(widths)
    pts = _Point3[point3(0, 0, 0)]
    faces = Face3[face3(1, 2, 3), face3(1, 3, 4)]
    for (i, w) in enumerate(widths)
        for v in (-0.5w, 0.0, 0.5w)
            push!(pts, point3(i / n, v, 0))
        end
        if i > 1
            a = length(pts) - 5
            for j in a:a+1
                push!(faces, face3(j, j+3, j+4), face3(j, j+4, j+1))
            end
        end
    end
    push!(pts, point3(1, 0, 0))
    k = length(pts)
    push!(faces, face3(k-3, k, k-2), face3(k-2, k, k-1))
    return RefMesh(String(name), _mesh(pts, faces), RGB(0.16, 0.55, 0.22))
end

function _check_leaf_params(p)
    for (key, value) in pairs(p)
        key in (:load, :rigidity, :bend) && isnothing(value) && continue
        value isa Real && isfinite(Float64(value)) ||
            throw(ArgumentError("Leaf $key must be a finite number"))
    end
    isnothing(p.load) == isnothing(p.rigidity) ||
        throw(ArgumentError("Supply both load and flexural rigidity"))
    if !isnothing(p.load)
        p.load >= 0 && p.rigidity > 0 ||
            throw(ArgumentError("Leaf load must be nonnegative and rigidity positive"))
    end
    if !isnothing(p.bend) && (!isnothing(p.load) || !iszero(p.rest_bend))
        throw(ArgumentError("Use bend alone for a prescribed curve or rest_bend with optional load and rigidity"))
    end
    return p
end

"""
    _leaf_prototype(name; bend=nothing, twist=0, rest_bend=0, load=nothing, rigidity=nothing)

Attach an illustrative cereal or broadleaf blade to its insertion frame.
Angles are degrees relative to the base. Positive bending curves towards
local -Z. Positive twist follows the right-hand rule about the midrib.

Choose a prescribed final bend or an unloaded rest bend, optionally subject
to a uniform line load along world -Z. Supply load and constant isotropic
flexural rigidity EI in consistent units, for example N/m and N m² with
lengths in metres. Only small additional deflections are represented.
"""
function _leaf_prototype(name::Symbol; bend=nothing, twist=0.0, rest_bend=0.0,
                         load=nothing, rigidity=nothing)
    defaults = _check_leaf_params((; bend, twist, rest_bend, load, rigidity))
    return _LeafPrototype(_leaf_grid(name), defaults, nothing)
end

# An irregular blade stores the coordinates of each vertex relative to the
# authored midrib once, on the prototype. The segment and fraction locate
# the section independently of the order or connectivity of the triangles.
struct _LeafBinding
    segment::Int
    fraction::Float64
    lateral::Float64
    relief::Float64
end

struct _LeafGuide
    path::Vector{SVector{3,Float64}}
    distance::Vector{Float64}
    bindings::Vector{_LeafBinding}
    width::Float64
    assume_unloaded::Bool
    basal_margin::Float64
end

function _leaf_binding(path, point, basal_margin=0.0)
    x, y, z = point
    tolerance = 4eps(Float32) * last(path)[1]
    all(isfinite, point) && -max(tolerance, basal_margin) <= x <= last(path)[1] + tolerance ||
        throw(ArgumentError("The midrib must span every vertex along X"))
    i = clamp(searchsortedfirst(path, point; by=first) - 1, 1, length(path)-1)
    a, b = path[i], path[i+1]
    t = (x - a[1]) / (b[1] - a[1])
    return _LeafBinding(i, t, y, z - (a[3] + t * (b[3] - a[3])))
end

function _check_leaf_guide(guide::_LeafGuide, p)
    if !isnothing(p.load) && !guide.assume_unloaded
        throw(ArgumentError("Loading an existing drawing requires assume_unloaded=true"))
    end
    if length(guide.path) == 2 &&
       !(iszero(something(p.bend, p.rest_bend)) && iszero(something(p.load, 0.0)))
        throw(ArgumentError("Bending requires at least three midrib stations"))
    end
end

function _leaf_prototype(ref::RefMesh; midrib, assume_unloaded::Bool=false,
                         bend=nothing, twist=0.0, rest_bend=0.0, load=nothing, rigidity=nothing)
    defaults = _check_leaf_params((; bend, twist, rest_bend, load, rigidity))
    path = [_attachment_vector(p) for p in midrib]
    length(path) >= 2 && first(path) == _ZERO3 && all(v -> iszero(v[2]), path) &&
        all(i -> path[i][1] > path[i-1][1], 2:length(path)) ||
        throw(ArgumentError("Use at least two XZ midrib points from (0,0,0) with increasing X"))
    distance = cumsum([0.0; norm.(diff(path))])
    isfinite(last(distance)) || throw(ArgumentError("Invalid midrib length"))
    vertices = GeometryBasics.coordinates(ref.mesh)
    isempty(vertices) && throw(ArgumentError("An attached mesh requires vertices"))
    # A few SMB petioles straddle X=0. Keep the small overhang in the
    # clamped first segment with zero twist, without moving the base.
    basal_margin = _guide_kind(ref.name) === :blade ? 0.01 * last(path)[1] : 0.0
    bindings = [_leaf_binding(path, p, basal_margin) for p in vertices]
    lo, hi = extrema(p -> p[2], vertices)
    isfinite(hi-lo) && hi > lo || throw(ArgumentError("A blade needs nonzero width"))
    guide = _LeafGuide(path, distance, bindings, hi-lo, assume_unloaded, basal_margin)
    _check_leaf_guide(guide, defaults)
    return _LeafPrototype(ref, defaults, guide)
end

# Only this compact pose persists in the MTG. The segment frames are transient,
# local to a single materialization, even for mechanically loaded blades.
struct _LeafPose{G}
    guide::G
    gravity::SVector{3,Float64}
    len::Float64
    width::Float64
    bend::Float64
    twist::Float64
    weight_over_ei::Float64
end

function _leaf_pose(guide, p, rot, len, width)
    _check_leaf_params(p)
    isnothing(guide) || _check_leaf_guide(guide, p)
    isfinite(len) && isfinite(width) && len >= 0 && width >= 0 ||
        throw(ArgumentError("Leaf length and width must be finite and nonnegative"))
    bend = deg2rad(Float64(something(p.bend, p.rest_bend)))
    twist = deg2rad(Float64(p.twist))
    load = isnothing(p.load) ? 0.0 : Float64(p.load) / Float64(p.rigidity)
    isfinite(load * len^3) || throw(ArgumentError("Invalid load, length or rigidity scale"))
    if iszero(bend) && iszero(twist) && iszero(load)
        isnothing(guide) && return _point_map_scale(:x, len, width, 1.0)
        scale = len / last(guide.distance)
        return _point_map_scale(:x, scale, width / guide.width, scale)
    end
    return _LeafPose(guide, transpose(rot) * (-_unit_axis(:z)), len, width, bend, twist, load)
end

# Each interval contributes its own line weight acting at its midpoint.
# Accumulate the lever arms backwards, then integrate the small rotations
# forwards. On a regular grid this reduces to the usual q ds³/EI coefficient.
function _leaf_rotations(pose, tangents, lengths)
    n = length(tangents)
    turns = fill(_ZERO3, n)
    if !iszero(pose.weight_over_ei)
        arm = _ZERO3
        downstream = 0.0
        for i in n:-1:2
            t, ds = tangents[i], lengths[i]
            arm += (downstream + ds / 2) * ds * t
            downstream += ds
            moment = cross(arm, pose.gravity)
            # A joint rotates the two adjacent segment directions relative
            # to each other. Integrate curvature between their midpoints.
            spacing = (lengths[i-1] + ds) / 2
            turns[i] = (pose.weight_over_ei * spacing) * (moment - dot(moment, t) * t)
        end
    end
    flex = _I3
    rotations = Vector{typeof(_I3)}(undef, n)
    for i in eachindex(turns)
        angle = norm(turns[i])
        if !iszero(angle)
            flex = flex * _axis_angle_world_rotation(turns[i], angle)
        end
        rotations[i] = flex
    end
    return rotations
end

function _leaf_sections(pose::_LeafPose{Nothing})
    n = _LEAF_SEGMENTS
    ds = pose.len / n
    tangents = [RotY(pose.bend * (i / (n - 1))) * _unit_axis(:x) for i in 0:n-1]
    rotations = _leaf_rotations(pose, tangents, fill(ds, n))
    midrib = fill(_ZERO3, n + 1)
    lateral = fill(_ZERO3, n + 1)
    for i in 1:n
        tangent, flex = tangents[i], rotations[i]
        midrib[i+1] = midrib[i] + ds * (flex * tangent)
        s, c = sincos(pose.twist * ((i - 1) / n))
        side = _unit_axis(:y)
        lateral[i] = pose.width * (flex * (c * side + s * cross(tangent, side)))
    end
    return function (point)
        row = round(Int, point[1] * n) + 1
        midrib[row] + point[2] * lateral[row]
    end
end

function _leaf_sections(pose::_LeafPose{_LeafGuide})
    guide = pose.guide
    d = guide.distance
    scale = pose.len / last(d)
    lengths = diff(d)
    axes = diff(guide.path) ./ lengths
    # Clamp the first segment. Bend is additional to the drawing's own shape.
    bend = [RotY(iszero(pose.bend) ? 0.0 : pose.bend * d[i] / d[end-1])
            for i in eachindex(axes)]
    tangents = bend .* axes
    rotations = _leaf_rotations(pose, tangents, scale .* lengths)
    rib = fill(_ZERO3, length(d))
    for i in eachindex(axes)
        rib[i+1] = rib[i] + (scale * lengths[i]) * (rotations[i] * tangents[i])
    end
    return function (binding::_LeafBinding)
        i, t = binding.segment, binding.fraction
        u = max(0.0, (d[i] + t * lengths[i]) / last(d))
        center = rib[i] + t * (rib[i+1] - rib[i])
        offset = SVector(0.0, binding.lateral * pose.width / guide.width, binding.relief * scale)
        twist = _axis_angle_world_rotation(axes[i], pose.twist * u)
        return center + rotations[i] * (bend[i] * (twist * offset))
    end
end

# Preserve PointMappedGeometry's callable contract for single-point inspection.
# Bulk materialization evaluates sections just once and uses shared bindings.
(p::_LeafPose{Nothing})(point) = _leaf_sections(p)(point)
(p::_LeafPose{_LeafGuide})(point) =
    _leaf_sections(p)(_leaf_binding(p.guide.path, point, p.guide.basal_margin))

function apply_point_map_to_mesh(p::_LeafPose{Nothing}, params, mesh)
    return apply_point_map_to_mesh(_leaf_sections(p), params, mesh)
end

function apply_point_map_to_mesh(p::_LeafPose{_LeafGuide}, params, mesh)
    section = _leaf_sections(p)
    vertices = [point3(section(b)) for b in p.guide.bindings]
    return _mesh(vertices, _faces(mesh))
end

"""
    reference_mesh(ref::RefMesh; skeleton=nothing, length=nothing, width=nothing, kwargs...)

Pose a drawing with a gallery skeleton file or a measured midrib as in [`organ_prototype`](@ref).
By default keep the original developed length and lateral span. The returned
mesh is a snapshot, with the original triangle connectivity and material.
"""
function reference_mesh(ref::RefMesh; skeleton=nothing, length=nothing, width=nothing, kwargs...)
    proto = _guided_prototype(ref, skeleton; kwargs...)
    if proto isa _CompoundPrototype
        return _drawing_reference(proto; length, width)
    end
    len = Float64(something(length, last(proto.guide.distance)))
    wid = Float64(something(width, proto.guide.width))
    map = _leaf_pose(proto.guide, proto.defaults, _I3, len, wid)
    mesh = geometry_to_mesh(PointMappedGeometry(ref, map))
    return RefMesh(ref.name, mesh, ref.material)
end

function _geometry_from_prototype(
    node, proto::_LeafPrototype, params, convention::GeometryConvention,
    rot::SMatrix{3,3,Float64,9}, base::SVector{3,Float64},
    len::Float64, width::Float64, thickness::Float64;
    dUp::Real=1.0, dDwn::Real=1.0, warn_missing::Bool=false,
)
    convention.length_axis === :x ||
        throw(ArgumentError("Leaf blades require the AMAP convention with length along +X"))
    # Thickness belongs to the tissue. It must not scale out-of-plane deflection.
    map = _leaf_pose(proto.guide, params, rot, len, width)
    return PointMappedGeometry(proto.ref_mesh, map; transformation=_frame_transform(rot, base))
end

function _leaf_mesh(name::Symbol; length=1.0,
                    width=length * (name === :cereal ? 0.10 : name === :lobed ? 0.65 : 0.47),
                    kwargs...)
    proto = _leaf_prototype(name; kwargs...)
    map = _leaf_pose(proto.guide, proto.defaults, _I3, Float64(length), Float64(width))
    return geometry_to_mesh(PointMappedGeometry(proto.ref_mesh, map))
end

function _leaf_reference(name::Symbol; kwargs...)
    return RefMesh(String(name), _leaf_mesh(name; kwargs...), RGB(0.16, 0.55, 0.22))
end
