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
    return _DrawingBindings(segments, vertices, xmax - xmin, ymax - ymin, 0, length(paths)-1)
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
    isempty(kwargs) || throw(ArgumentError("Estimated compound axes accept only prescribed angles"))
    b = _drawing_bindings(GeometryBasics.coordinates(ref.mesh), skeleton)
    angles = _compound_angles(b; bend, twist, leaflet_bend, leaflet_twist)
    return _CompoundPrototype(ref, b, angles)
end

function _drawing_reference(ref, skeleton; length=nothing, width=nothing, kwargs...)
    proto = _drawing_prototype(ref, skeleton; kwargs...)
    b = proto.bindings
    p = _compound_params(something(length, b.length), something(width, b.width), proto.defaults)
    return RefMesh(ref.name, apply_point_map_to_mesh(b, p, ref.mesh), ref.material)
end
