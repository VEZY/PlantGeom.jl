# Bind the original vertices to the estimated 3D axes. Each segment starts at
# the posed tip of its parent. Store the change of frame relative to the parent
# at rest so native curvature is still present when every added angle is zero.
struct _DrawingSegment
    parent::Int
    axis::Int
    frame::SMatrix{3,3,Float64,9}
    length::Float64
    u0::Float64
    u1::Float64
end

struct _DrawingBindings
    segments::Vector{_DrawingSegment}
    vertices::Vector{Tuple{Int,Float64,SVector{3,Float64}}}
    length::Float64
    width::Float64
    branches::Int
    leaflets::Int
end

function _drawing_binding(p, path, first_segment, frames)
    best, nearest = Inf, (first_segment, 0.0, _ZERO3)
    for i in 1:length(path)-1
        edge = path[i+1] - path[i]
        t = clamp(dot(p - path[i], edge) / dot(edge, edge), 0.0, 1.0)
        offset = p - (path[i] + t * edge)
        distance = dot(offset, offset)
        if distance < best
            k = first_segment + i - 1
            best, nearest = distance, (k, t, transpose(frames[k]) * offset)
        end
    end
    return nearest
end

function _drawing_bindings(points, skeleton)
    paths, owners = skeleton.paths, skeleton.owners
    segments = _DrawingSegment[]
    frames = SMatrix{3,3,Float64,9}[]
    starts = Int[]
    for (axis, path) in enumerate(paths)
        push!(starts, length(segments) + 1)
        # A child attaches to an existing carrier station, possibly the base.
        joint = findfirst(==(first(path)), first(paths))
        isnothing(joint) && throw(ArgumentError("Detached guide"))
        parent = joint - 1
        edges = diff(path)
        lengths = norm.(edges)
        all(>(0), lengths) || throw(ArgumentError("Repeated guide station"))
        stations = cumsum([0.0; lengths])
        stations ./= last(stations)
        for i in eachindex(edges)
            x = edges[i] / lengths[i]
            lateral = abs(x[3]) > 1 - 1e-10 ? cross(x, SVector(1., 0., 0.)) :
                                              SVector(-x[2], x[1], 0.)
            y = lateral / norm(lateral)
            frame = hcat(x, y, cross(x, y))
            relative = iszero(parent) ? frame : transpose(frames[parent]) * frame
            push!(segments, _DrawingSegment(parent, axis, relative, lengths[i],
                                            stations[i], stations[i+1]))
            push!(frames, frame)
            parent = length(segments)
        end
    end
    vertices = [_drawing_binding(_svec3(p), paths[a], starts[a], frames)
                for (p, a) in zip(points, owners)]
    xmin, xmax = extrema(p -> Float64(p[1]), points)
    ymin, ymax = extrema(p -> Float64(p[2]), points)
    # Some leaf drawings are edge-on, with no projected width along Y.
    span = xmax - xmin
    span > 0 || throw(ArgumentError("A drawing needs a positive X span"))
    width = ymax > ymin ? ymax - ymin : span
    return _DrawingBindings(segments, vertices, span, width, 0, length(paths)-1)
end

function _drawing_poses(bindings, params)
    poses = _CompoundPose[]
    sizehint!(poses, length(bindings.segments))
    for seg in bindings.segments
        origin, basis = iszero(seg.parent) ? (_ZERO3, _I3) :
                        _compound_section(poses[seg.parent], 1.0)
        leaf = seg.axis - 1
        bend = iszero(leaf) ? params.bend : _leaflet_angle(params.leaflet_bend, leaf)
        twist = iszero(leaf) ? params.twist : _leaflet_angle(params.leaflet_twist, leaf)
        fraction = seg.u1 - seg.u0
        push!(poses, _CompoundPose(origin, basis * seg.frame, seg.length,
                                   deg2rad(bend * fraction), deg2rad(twist * fraction)))
    end
    return poses
end

function apply_point_map_to_mesh(b::_DrawingBindings, p, mesh)
    sx = p.length / b.length
    scale = SVector(sx, p.width / b.width, sx)
    poses = _drawing_poses(b, p)
    points = map(b.vertices) do (k, t, offset)
        centre, frame = _compound_section(poses[k], t)
        point3(scale .* (centre + frame * offset))
    end
    return _mesh(points, _faces(mesh))
end

function _drawing_prototype(ref, skeleton; bend=0, twist=0, leaflet_bend=0,
                            leaflet_twist=0, kwargs...)
    isempty(kwargs) || throw(ArgumentError("Drawing skeletons accept only prescribed angles"))
    b = _drawing_bindings(GeometryBasics.coordinates(ref.mesh), skeleton)
    if iszero(b.leaflets) && !(leaflet_bend == 0 && leaflet_twist == 0)
        throw(ArgumentError("A single axis has no leaflet angles"))
    end
    angles = _compound_angles(b; bend, twist, leaflet_bend, leaflet_twist)
    return _CompoundPrototype(ref, b, angles)
end

function _drawing_reference(proto; length, width)
    ref = proto.ref_mesh
    b = proto.bindings
    p = _compound_params(something(length, b.length), something(width, b.width), proto.defaults)
    if p.length == b.length && p.width == b.width &&
       all(a -> a isa Real ? iszero(a) : all(iszero, a), values(proto.defaults))
        return ref
    end
    return RefMesh(ref.name, apply_point_map_to_mesh(b, p, ref.mesh), ref.material)
end

# The gallery and Julia use one-based axis and station IDs in JSON. The
# insertion is stored once on the parent, including for a shared fan.
function _read_skeleton(file::AbstractString, ref::RefMesh)
    data = JSON.parsefile(file)
    field(obj, key) = obj isa AbstractDict && haskey(obj, key) ? obj[key] :
                      throw(ArgumentError("Missing skeleton field: $key"))
    valid_id(x) = x isa Real && !(x isa Bool) && isinteger(x)
    matches(x, n) = valid_id(x) && x == n
    field(data, "format") == "PlantGeom.skeleton" && matches(field(data, "version"), 1) ||
        throw(ArgumentError("Expected a PlantGeom skeleton (version 1)"))
    points = GeometryBasics.coordinates(ref.mesh)
    field(data, "mesh") == ref.name && matches(field(data, "vertex_count"), length(points)) &&
        matches(field(data, "triangle_count"), length(GeometryBasics.faces(ref.mesh))) ||
        throw(ArgumentError("Expected a skeleton for $(ref.name)"))
    axes = field(data, "axes")
    axes isa AbstractVector && !isempty(axes) || throw(ArgumentError("Missing skeleton axes"))
    paths = Vector{SVector{3,Float64}}[]
    span = maximum(p -> maximum(abs, p), points)
    for (i, axis) in enumerate(axes)
        main = i == 1
        matches(field(axis, "id"), i) && field(axis, "role") == (main ? "main" : "side") ||
            throw(ArgumentError("Invalid skeleton axis $i"))
        parent, station = field(axis, "parent"), field(axis, "parent_station")
        path = SVector{3,Float64}[]
        if main
            isnothing(parent) && isnothing(station) ||
                throw(ArgumentError("The main axis cannot have a parent"))
        else
            matches(parent, 1) && valid_id(station) && 1 <= station <= length(paths[1]) ||
                throw(ArgumentError("Invalid insertion for axis $i"))
            push!(path, paths[1][Int(station)])
        end
        coords = field(axis, "points")
        coords isa AbstractVector || throw(ArgumentError("Expected an array of points"))
        for p in coords
            p isa AbstractVector && length(p) == 3 &&
                all(x -> x isa Real && !(x isa Bool) && isfinite(x) && abs(x) <= 10span, p) ||
                throw(ArgumentError("Invalid coordinates for axis $i"))
            push!(path, _svec3(p))
        end
        length(path) >= 2 && all(d -> norm(d) > 1e-10span, diff(path)) ||
            throw(ArgumentError("Each axis needs distinct stations"))
        if main && (first(path) != _ZERO3 || !allunique(p + _ZERO3 for p in path))
            throw(ArgumentError("Expected a main axis from the origin with distinct stations"))
        end
        push!(paths, path)
    end
    ids = field(data, "vertex_axes")
    ids isa AbstractVector && length(ids) == length(points) &&
        all(i -> valid_id(i) && 1 <= i <= length(paths), ids) ||
        throw(ArgumentError("Invalid skeleton vertex assignments"))
    return (; paths, owners=Int.(ids))
end
