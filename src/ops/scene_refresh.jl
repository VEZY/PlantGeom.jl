# Write directly into the next snapshot. An unchanged node can move in the
# traversal after pruning, so its vertex and face offsets are independent.
function _copy_scene_part!(points, faces, previous, span)
    offset = length(points) + 1 - first(span.vertices)
    source_points = GeometryBasics.coordinates(previous.merged_mesh)
    source_faces = GeometryBasics.faces(previous.merged_mesh)
    append!(points, view(source_points, span.vertices))
    if iszero(offset)
        append!(faces, view(source_faces, span.faces))
    else
        for i in span.faces
            a, b, c = source_faces[i]
            push!(faces, Face3(a + offset, b + offset, c + offset))
        end
    end
    return nothing
end

"""
    refresh_scene(previous::SceneGeometry; changed_nodes, compute_area=true,
                  compute_barycenter=true, source_topology_id=true)

Build a new scene from the current state of `previous.mtg`. Only new or changed
geometries are materialized. Other vertex and triangle blocks are copied from
the previous snapshot in current MTG traversal order. Removed nodes disappear.
The two snapshots share the MTG, but have independent mesh and face arrays.

Supply MTG node IDs for all geometries edited in place, including every user
of a modified shared prototype. Replaced geometry objects are detected
automatically. Geometry nodes must have unique MTG IDs. Shared botanical
source IDs are supported. Use `changed_nodes=Int[]` when edits only replace, insert or
remove objects. Treat the prepared arrays and summaries as read-only.
Preserve the scene domain and units, and invalidate downstream caches as for
a full rebuild. The caller manages the MTG version.

```julia
scene = prepare_scene(mtg)
# After changing the transformation of a leaf in place
bump_scene_version!(mtg)
scene = refresh_scene(scene; changed_nodes=[node_id(leaf)])
```
"""
function refresh_scene(previous::SceneGeometry; changed_nodes, compute_area::Bool=true,
                       compute_barycenter::Bool=true, source_topology_id::Bool=true)
    mtg = previous.mtg
    mtg === nothing && throw(ArgumentError("refresh requires an MTG-backed scene"))
    dirty = Set{Int}(changed_nodes)
    roots, new_roots = _normalize_scene_source_instances!(mtg)
    return _assemble_scene(mtg, roots, new_roots, previous.source_path,
        previous.scene_xy_bounds, previous.units; compute_area, compute_barycenter,
        source_topology_id, previous, dirty)
end
