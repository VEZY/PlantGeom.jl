# Each axis is attached at u along its parent. In the local parent frame,
# (dx, dy) gives the rest vector in units of leaf length and width.
struct _CompoundAxis
    parent::Int
    u::Float64
    dx::Float64
    dy::Float64
    halfwidth::Float64
    id::Int  # 0 carrier, negative branch number, positive terminal leaflet number
end

struct _CompoundBindings
    axes::Vector{_CompoundAxis}
    vertices::Vector{Tuple{Int,Float64,Float64,Float64}}  # axis, station, transverse, normal
    branches::Int
    leaflets::Int
end

struct _CompoundPrototype{R<:RefMesh,D<:NamedTuple} <: AbstractParametricPrototype
    ref_mesh::R
    bindings::_CompoundBindings
    defaults::D
end

_prototype_aliases(::_CompoundPrototype) = (
    bend=(:LeafBend,), twist=(:LeafTwist,),
    branch_bend=(:BranchBend,), branch_twist=(:BranchTwist,),
    leaflet_bend=(:LeafletBend,), leaflet_twist=(:LeafletTwist,),
)
_prototype_metadata(::_CompoundPrototype) = (
    bend="Carrier tip angle in degrees", twist="Carrier twist in degrees",
    branch_bend="Branch bend in degrees, scalar or one per branch in depth-first order",
    branch_twist="Branch twist in degrees, scalar or one per branch in depth-first order",
    leaflet_bend="Local bend in degrees, scalar or one per leaflet in layout order",
    leaflet_twist="Local twist in degrees, scalar or one per leaflet in layout order",
)

_compound_width(name) = name === :pinnate ? 0.62 : name === :bipinnate ? 0.68 : 1.05

# Symmetry is a property of the built-in examples only.
function _paired_leaflets(pairs, scale=1.0)
    return [(; u, dx=scale*dx, dy=side*scale*dy, halfwidth=scale*w)
            for (u, dx, dy, w) in pairs for side in (iszero(dy) ? (1,) : (-1, 1))]
end

function _compound_layout(name)
    if name === :pinnate
        return 0.72, _paired_leaflets([
            (0.25, 0.12, 0.50, 0.106), (0.50, 0.14, 0.47, 0.117),
            (0.75, 0.16, 0.40, 0.105), (1.0, 0.28, 0.0, 0.120)])
    elseif name === :palmate
        return 0.40, _paired_leaflets([
            (1.0, 0.16, 0.50, 0.077), (1.0, 0.45, 0.32, 0.090), (1.0, 0.60, 0.0, 0.098)])
    elseif name === :bipinnate
        pinnae = [(0.25, 0.068, 0.370, 1.0), (0.50, 0.099, 0.385, 1.0),
                  (0.75, 0.114, 0.335, 0.92), (1.0, 0.126, 0.245, 0.78)]
        tips = [(0.235, 0.042, 0.098, 0.026), (0.50, 0.047, 0.103, 0.028),
                (0.765, 0.053, 0.092, 0.026), (1.0, 0.084, 0.0, 0.027)]
        return 0.834, [(; u, dx, dy=side*dy, leaflets=_paired_leaflets(tips, scale))
                       for (u, dx, dy, scale) in pinnae for side in (-1, 1)]
    end
    throw(ArgumentError("Unknown compound leaf shape: $name"))
end

function _compound_number(value)
    value isa Real && isfinite(Float64(value)) ||
        throw(ArgumentError("Compound leaf parameters must be finite numbers"))
    return Float64(value)
end

# Flatten the tree once, before reconstruction. Reusing the same list of
# children on sister axes is valid, but a cycle cannot represent a leaf.
function _compound_tree(carrier, layout)
    axes = [_CompoundAxis(0, 0, carrier, 0, 0, 0)]
    active = Base.IdSet{Any}()
    branches, blades = 0, 0
    function visit(parent, children)
        Base.@nospecialize children
        children isa Union{Tuple,AbstractVector} && !isempty(children) ||
            throw(ArgumentError("Supply a nonempty vector or tuple of leaflet records"))
        children in active && throw(ArgumentError("Cyclic compound leaf layout"))
        push!(active, children)
        for item in children
            item isa NamedTuple && length(item) == 4 && haskey(item, :u) &&
                haskey(item, :dx) && haskey(item, :dy) &&
                (haskey(item, :leaflets) || haskey(item, :halfwidth)) ||
                throw(ArgumentError("Specify u, dx, dy and either halfwidth or leaflets"))
            u, dx, dy = _compound_number.((item.u, item.dx, item.dy))
            0 <= u <= 1 && !(iszero(dx) && iszero(dy)) ||
                throw(ArgumentError("Require u in [0,1] and a nonzero axis vector"))
            if haskey(item, :leaflets)
                branches += 1
                push!(axes, _CompoundAxis(parent, u, dx, dy, 0, -branches))
                visit(length(axes), item.leaflets)
            else
                w = _compound_number(item.halfwidth)
                w > 0 || throw(ArgumentError("Leaflet halfwidth must be positive"))
                blades += 1
                push!(axes, _CompoundAxis(parent, u, dx, dy, w, blades))
            end
        end
        delete!(active, children)
    end
    visit(1, layout)
    return axes, branches, blades
end

function _compound_template(name; carrier=nothing, leaflets=nothing)
    default, layout = _compound_layout(name)
    carrier = _compound_number(something(carrier, default))
    0 < carrier <= 1 || throw(ArgumentError("Carrier must be a length fraction in (0,1]"))
    axes, branches, blades = _compound_tree(carrier, something(leaflets, layout))
    vertices = Tuple{Int,Float64,Float64,Float64}[]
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
    stations = [Float64[] for _ in axes]
    for axis in axes
        axis.parent > 0 && push!(stations[axis.parent], axis.u)
    end
    for (index, axis) in enumerate(axes)
        bind(t, w, h) = (index, t, w, h)
        if axis.id <= 0
            n = iszero(axis.id) ? 16 : 8
            knots = sort!(unique!(append!(stations[index], range(0.0, 1.0; length=n+1))))
            tube(bind, knots, iszero(axis.id) ? 0.007 : 0.004)
            continue
        end
        neck = 0.17
        slender = axis.halfwidth < 0.05
        start = tube((t, w, h) -> bind(neck * t, w, h),
                     slender ? (0, 1) : (0, 0.5, 1), min(0.0035, axis.halfwidth * 0.055))
        # Share the petiolule end with the base of its blade.
        n = slender ? 8 : 12
        for i in 1:n-1
            t = i / n
            v = neck + (1 - neck) * t
            radius = axis.halfwidth * sinpi(t)^0.9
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
    return _CompoundBindings(axes, vertices, branches, blades), faces
end

# Browser indices are zero-based. The signed IDs still index the angle lists.
function _compound_bindings(name)
    b = first(_compound_template(name))
    axes = [(; parent=a.parent-1, u=a.u, dx=a.dx, dy=a.dy, id=a.id) for a in b.axes]
    vertices = [(index-1, t, w, h) for (index, t, w, h) in b.vertices]
    return (; axes, vertices)
end

# Constant-curvature integration. The circular arc has developed length s.
function _compound_arc(s, angle)
    half = angle / 2
    return s * sinc(half / pi) * SVector(cos(half), 0.0, -sin(half))
end

_leaflet_angle(a::Real, id) = a
_leaflet_angle(a::Tuple, id) = a[abs(id)]

struct _CompoundPose
    base::SVector{3,Float64}
    frame::SMatrix{3,3,Float64,9}
    length::Float64
    bend::Float64
    twist::Float64
end

function _compound_section(pose, t)
    angle = t * pose.bend
    centre = pose.base + pose.frame * _compound_arc(t * pose.length, angle)
    frame = pose.frame * RotY(angle) * RotX(t * pose.twist)
    return centre, frame
end

# Materialization is a linear pass. Each parent supplies a moving frame at
# every child attachment. No pose arrays survive in the reconstructed MTG.
function _compound_poses(bindings, p)
    poses = Vector{_CompoundPose}(undef, length(bindings.axes))
    for (index, axis) in enumerate(bindings.axes)
        x, y = p.length * axis.dx, p.width * axis.dy
        if iszero(axis.id)
            origin, frame = _ZERO3, _I3
            bend, twist = p.bend, p.twist
        else
            origin, basis = _compound_section(poses[axis.parent], axis.u)
            frame = basis * RotZ(atan(y, x))
            branch = axis.id < 0
            bend = _leaflet_angle(branch ? p.branch_bend : p.leaflet_bend, axis.id)
            twist = _leaflet_angle(branch ? p.branch_twist : p.leaflet_twist, axis.id)
        end
        poses[index] = _CompoundPose(origin, frame, hypot(x, y), deg2rad(bend), deg2rad(twist))
    end
    return poses
end

function _compound_points(bindings, p)
    poses = _compound_poses(bindings, p)
    map(bindings.vertices) do (index, t, w, h)
        centre, frame = _compound_section(poses[index], t)
        point3(centre + frame * SVector(0.0, p.width * w, p.length * h))
    end
end

function _compound_angles(bindings; bend=0, twist=0, branch_bend=0, branch_twist=0,
                          leaflet_bend=0, leaflet_twist=0)
    function angles(a, n, role)
        a isa Real && return _compound_number(a)
        a isa Union{AbstractVector,Tuple} && length(a) == n ||
            throw(ArgumentError("Expected a single angle or one value per $role ($n)"))
        return map(_compound_number, Tuple(a))
    end
    return (; bend=_compound_number(bend), twist=_compound_number(twist),
            branch_bend=angles(branch_bend, bindings.branches, "branch"),
            branch_twist=angles(branch_twist, bindings.branches, "branch"),
            leaflet_bend=angles(leaflet_bend, bindings.leaflets, "leaflet"),
            leaflet_twist=angles(leaflet_twist, bindings.leaflets, "leaflet"))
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

function _compound_reference(name; length=1.0, width=length * _compound_width(name),
                             carrier=nothing, leaflets=nothing, kwargs...)
    bindings, faces = _compound_template(name; carrier, leaflets)
    params = _compound_params(length, width, _compound_angles(bindings; kwargs...))
    return _compound_rest(name, bindings, faces, params)
end

function _compound_prototype(name; carrier=nothing, leaflets=nothing, kwargs...)
    bindings, faces = _compound_template(name; carrier, leaflets)
    params = _compound_params(1.0, _compound_width(name), _compound_angles(bindings))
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
