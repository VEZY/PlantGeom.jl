"""
    ContactSphere(center, radius)

A closed ball in world coordinates, with a finite three-dimensional center
and a finite, nonnegative radius. Use the same length unit as the mesh.
Increase the radius by a required clearance before constructing the ball.

```julia
obstacle = ContactSphere((1.0, 0.0, 2.0), 0.25)
```
"""
struct ContactSphere
    center::_Vec3
    radius::Float64
    function ContactSphere(center, radius::Real)
        length(center) == 3 || throw(ArgumentError("Expected a three-dimensional center"))
        c, r = vec3(center), Float64(radius)
        all(isfinite, c) || throw(ArgumentError("Expected a finite sphere center"))
        isfinite(r) && radius >= 0 || throw(ArgumentError("Expected a finite nonnegative radius"))
        return new(c, r)
    end
end

# Translate each triangle by the center, then measure from the origin.
@inline function _sphere_segment_dist2(a, b)
    e = b - a
    l = dot(e, e)
    iszero(l) && return dot(a, a)
    p = a + clamp(-dot(a, e) / l, 0.0, 1.0) * e
    return dot(p, p)
end

@inline function _sphere_triangle_dist2(points, face, center)
    i, j, k = face3(face)
    a = vec3(points[i]) - center
    b = vec3(points[j]) - center
    c = vec3(points[k]) - center
    n = cross(b - a, c - a)
    q = dot(n, n)
    if q > 0 && dot(cross(a, b), n) >= 0 && dot(cross(b, c), n) >= 0 &&
       dot(cross(c, a), n) >= 0
        return dot(a, n)^2 / q
    end
    # The closest point lies on an edge. This also covers segments and points.
    return min(_sphere_segment_dist2(a, b), _sphere_segment_dist2(b, c),
               _sphere_segment_dist2(c, a))
end

@inline function _sphere_box(ball)
    c = _svec3(ball.center)
    return _ContactBox(1, c .- ball.radius, c .+ ball.radius)
end

# A trial mesh is transient. Reject distant balls using one mesh box and
# scan faces directly without constructing a new face tree for each pose.
function _sphere_query(mesh::GeometryBasics.Mesh{3}, balls::AbstractVector{ContactSphere},
                       ::Val{first_hit}) where {first_hit}
    count, total = 0, 0.0
    isempty(balls) && return first_hit ? false : (count, total)
    box = _contact_slot!(_ContactBox[], 0, mesh)
    points, faces = GeometryBasics.coordinates(mesh), GeometryBasics.faces(mesh)
    for ball in balls
        _contact_overlaps(box, _sphere_box(ball)) || continue
        best = ball.radius^2
        for f in faces
            d2 = _sphere_triangle_dist2(points, f, ball.center)
            first_hit && d2 <= best && return true
            best = min(best, d2)
            iszero(best) && !first_hit && break
        end
        depth = max(0.0, ball.radius - sqrt(best))
        count += depth > 0
        total += depth^2
    end
    return first_hit ? false : (count, total)
end

# For a persistent index the sphere box acts as a single leaf opposite
# the mesh's cached face tree. Specialize at the concrete mesh boundary.
function _sphere_tree_query(mesh, tree, box, ball, ::Val{first_hit}) where {first_hit}
    points, faces = GeometryBasics.coordinates(mesh), GeometryBasics.faces(mesh)
    r2 = ball.radius^2
    best = Ref(r2)
    hit = _contact_face_pairs(tree, (box,)) do node, _
        d2 = _sphere_triangle_dist2(points, faces[node.index], ball.center)
        first_hit && return d2 <= r2
        best[] = min(best[], d2)
        return iszero(best[])
    end
    return first_hit ? hit : max(0.0, ball.radius - sqrt(best[]))
end

function _sphere_query(index::MeshContactIndex, ball::ContactSphere,
                       mode::Val{first_hit}) where {first_hit}
    count, total = 0, 0.0
    box = _sphere_box(ball)
    for other in index.boxes
        _contact_overlaps(other, box) || continue
        i = other.index
        value = _sphere_tree_query(index[i], _contact_cached_faces!(index, i), box, ball, mode)
        if first_hit
            value && return true
        else
            count += value > 0
            total += value^2
        end
    end
    return first_hit ? false : (count, total)
end

"""
    has_mesh_contact(mesh, balls::AbstractVector{ContactSphere}) -> Bool
    has_mesh_contact(index::MeshContactIndex, ball::ContactSphere) -> Bool

Stop at the first triangle touching or entering a closed ball. Tangency
counts, as does a triangle entirely inside the ball. A ball entirely inside
a closed mesh without touching any triangle gives no contact.
"""
has_mesh_contact(mesh::GeometryBasics.Mesh{3}, balls::AbstractVector{ContactSphere}) =
    _sphere_query(mesh, balls, Val(true))
has_mesh_contact(index::MeshContactIndex, ball::ContactSphere) =
    _sphere_query(index, ball, Val(true))

"""
    contact_penalty(mesh, balls::AbstractVector{ContactSphere})
    contact_penalty(ball::ContactSphere, index::MeshContactIndex)

Return `(count, depth_sum_squared)` over mesh–ball pairs. Each pair contributes
once, even when several triangles intersect the ball. Its depth is the radius
minus the minimum distance from the center to any triangle, clamped to zero.
Only positive depths count. A tangency therefore triggers `has_mesh_contact`
and contributes zero penalty. The second result is the sum of squared depths,
in squared mesh units.
"""
contact_penalty(mesh::GeometryBasics.Mesh{3}, balls::AbstractVector{ContactSphere}) =
    _sphere_query(mesh, balls, Val(false))
contact_penalty(ball::ContactSphere, index::MeshContactIndex) =
    _sphere_query(index, ball, Val(false))
