struct _ContactBox
    index::Int
    lo::SVector{3,Float64}
    hi::SVector{3,Float64}
end

function _contact_mesh_box!(result, i, mesh::GeometryBasics.Mesh{3})
    faces = GeometryBasics.faces(mesh)
    isempty(faces) && return nothing
    eltype(faces) <: GeometryBasics.TriangleFace || all(f -> length(f) == 3, faces) ||
        throw(ArgumentError("mesh_contacts requires triangular faces"))
    # Unreferenced vertices can only make this first filter more conservative.
    points = GeometryBasics.coordinates(mesh)
    lo = hi = _svec3(first(points))
    for point in points
        p = _svec3(point)
        lo, hi = min.(lo, p), max.(hi, p)
    end
    all(isfinite, lo) && all(isfinite, hi) ||
        throw(ArgumentError("mesh_contacts requires finite coordinates"))
    push!(result, _ContactBox(i, lo, hi))
    return nothing
end

function _contact_meshes(meshes)
    result = sizehint!(_ContactBox[], length(meshes))
    for (i, mesh) in pairs(meshes)
        _contact_mesh_box!(result, i, mesh)
    end
    return sort!(result; by=m -> m.lo[1], alg=Base.Sort.QuickSort)
end

@inline function _contact_vertices(points, face)
    i, j, k = face3(face)
    return _svec3(points[i]), _svec3(points[j]), _svec3(points[k])
end

_contact_faces(mesh::GeometryBasics.Mesh{3}) = _contact_faces!(_ContactBox[], mesh)

function _contact_faces!(result, mesh::GeometryBasics.Mesh{3})
    points = GeometryBasics.coordinates(mesh)
    faces = GeometryBasics.faces(mesh)
    # Keep consecutive triangles together. Parametric organs store adjacent
    # triangles in strips, so a bottom-up refit needs no spatial sort per pose.
    # Slots n:2n-1 are leaves, slots 1:n-1 bound their two children.
    n = length(faces)
    resize!(result, max(0, 2n - 1))
    for (offset, i) in enumerate(eachindex(faces))
        a, b, c = _contact_vertices(points, faces[i])
        result[n + offset - 1] = _ContactBox(i, min.(a, b, c), max.(a, b, c))
    end
    for i in (n - 1):-1:1
        a, b = result[2i], result[2i + 1]
        result[i] = _ContactBox(0, min.(a.lo, b.lo), max.(a.hi, b.hi))
    end
    return result
end

# Descend the two bounding volume hierarchies together. The original face
# indices and left/right order reach the exact test even on uneven trees.
function _contact_face_pairs(visit, left, right, i=1, j=1)
    a, b = left[i], right[j]
    _contact_overlaps(a, b) || return false
    if a.index == 0 && (b.index != 0 || i <= j)
        return _contact_face_pairs(visit, left, right, 2i, j) ||
               _contact_face_pairs(visit, left, right, 2i + 1, j)
    elseif b.index == 0
        return _contact_face_pairs(visit, left, right, i, 2j) ||
               _contact_face_pairs(visit, left, right, i, 2j + 1)
    end
    return visit(a, b)
end

# Only build face boxes for meshes reaching the narrow phase. Each side
# has its own cache, local to this query, even when the mesh indices coincide.
function _contact_faces!(cache, meshes, i)
    slot = i - firstindex(meshes) + 1
    if !isassigned(cache, slot)
        cache[slot] = _contact_faces(meshes[i])
    end
    return cache[slot]
end

# Both lists are sorted by lower x. Visit pairs in the pass where the second
# box starts later, assigning ties to the forward pass only. Stop on success.
function _contact_pass(visit, first, second, reverse_order)
    start = 1
    for a in first
        while start <= length(second)
            x = second[start].lo[1]
            (reverse_order ? x > a.lo[1] : x >= a.lo[1]) && break
            start += 1
        end
        for j in start:length(second)
            b = second[j]
            b.lo[1] > a.hi[1] && break
            (b.lo[2] > a.hi[2] || a.lo[2] > b.hi[2]) && continue
            (b.lo[3] > a.hi[3] || a.lo[3] > b.hi[3]) && continue
            (reverse_order ? visit(b, a) : visit(a, b)) && return true
        end
    end
    return false
end

_contact_sweep(visit, left, right) =
    _contact_pass(visit, left, right, false) || _contact_pass(visit, right, left, true)

@inline function _contact_separated(axis, a, b)
    pa = map(p -> dot(axis, p), a)
    pb = map(p -> dot(axis, p), b)
    # An exactly zero axis cannot separate. Keep equality for tangencies.
    tol = 32 * eps(Float64) * maximum(abs, axis)
    return maximum(pa) + tol < minimum(pb) || maximum(pb) + tol < minimum(pa)
end

@inline _contact_edges(t) = (t[2] - t[1], t[3] - t[2], t[1] - t[3])

function _contact_triangles(left, right, va, vb)
    # Translate and rescale each candidate pair before taking products.
    origin = va[1]
    span = maximum(max.(left.hi, right.hi) - min.(left.lo, right.lo))
    iszero(span) && return true
    a = map(p -> (p - origin) / span, va)
    b = map(p -> (p - origin) / span, vb)
    ea, eb = _contact_edges(a), _contact_edges(b)
    na, nb = cross(ea[1], ea[2]), cross(eb[1], eb[2])
    _contact_separated(na, a, b) && return false
    _contact_separated(nb, a, b) && return false
    for u in ea, v in eb
        _contact_separated(cross(u, v), a, b) && return false
    end
    # In a common plane all axes above are normal to the plane. Also test
    # in-plane edge normals, including the case of a segment on a triangle.
    for e in (ea..., eb...)
        _contact_separated(cross(na, e), a, b) && return false
        _contact_separated(cross(nb, e), a, b) && return false
    end
    if max(maximum(abs, na), maximum(abs, nb)) <= 32 * eps(Float64)
        # For two segments, also test their in-plane edge normals and the
        # transverse offset between parallel lines. This covers points too.
        n = cross(argmax(norm, ea), argmax(norm, eb))
        for e in (ea..., eb...)
            _contact_separated(e, a, b) && return false
            _contact_separated(cross(n, e), a, b) && return false
            _contact_separated(cross(cross(e, b[1]), e), a, b) && return false
        end
    end
    return true
end

# Specialize once per mesh pair, including for heterogeneous mesh collections.
function _contact_surfaces(left, right, left_boxes, right_boxes)
    lp, lf = GeometryBasics.coordinates(left), GeometryBasics.faces(left)
    rp, rf = GeometryBasics.coordinates(right), GeometryBasics.faces(right)
    return _contact_face_pairs(left_boxes, right_boxes) do a, b
        va = _contact_vertices(lp, lf[a.index])
        vb = _contact_vertices(rp, rf[b.index])
        return _contact_triangles(a, b, va, vb)
    end
end

"""
    mesh_contacts(left, right) -> Vector{Tuple{Int,Int}}

Find all pairs of intersecting surfaces in two vectors of triangular 3D
`GeometryBasics.Mesh` objects in the same world coordinates. Each pair
`(i, j)` refers to `left[i]` and `right[j]`. Results are sorted and unique.

Coplanar overlap and touching at a single edge or vertex count. A collapsed
triangle acts as a segment or point. Empty meshes contribute no contacts.
A surface entirely inside a closed mesh without touching it gives no contact.

Coordinates are converted to `Float64`. Bounding boxes must overlap, then
projection tests allow for rounding relative to the candidate triangles' span.

```jldoctest
julia> import GeometryBasics as GB

julia> points = [GB.Point3f(0,0,0), GB.Point3f(1,0,0), GB.Point3f(0,1,0)];

julia> m = GB.Mesh(points, [GB.GLTriangleFace(1,2,3)]);

julia> mesh_contacts([m], [m]) == [(1, 1)]
true
```
"""
function mesh_contacts(left::AbstractVector, right::AbstractVector)
    result = Tuple{Int,Int}[]
    (isempty(left) || isempty(right)) && return result
    left_cache = Vector{Vector{_ContactBox}}(undef, length(left))
    right_cache = Vector{Vector{_ContactBox}}(undef, length(right))
    _contact_sweep(_contact_meshes(left), _contact_meshes(right)) do a, b
        la = _contact_faces!(left_cache, left, a.index)
        rb = _contact_faces!(right_cache, right, b.index)
        if _contact_surfaces(left[a.index], right[b.index], la, rb)
            push!(result, (a.index, b.index))
        end
        return false
    end
    return sort!(result; alg=Base.Sort.QuickSort)
end

# Mesh IDs stay in input order for local queries. Sorting is confined to the
# full sweep, which considers each pair of distinct slots exactly once.
@inline function _contact_overlaps(a, b)
    return a.lo[1] <= b.hi[1] && b.lo[1] <= a.hi[1] &&
           a.lo[2] <= b.hi[2] && b.lo[2] <= a.hi[2] &&
           a.lo[3] <= b.hi[3] && b.lo[3] <= a.hi[3]
end

function _contact_pairs(faces_for, meshes, boxes)
    result = Tuple{Int,Int}[]
    for k in eachindex(boxes)
        a = boxes[k]
        for h in (k + 1):lastindex(boxes)
            b = boxes[h]
            b.lo[1] > a.hi[1] && break
            _contact_overlaps(a, b) || continue
            i, j = minmax(a.index, b.index)
            if _contact_surfaces(meshes[i], meshes[j], faces_for(i), faces_for(j))
                push!(result, (i, j))
            end
        end
    end
    return sort!(result; alg=Base.Sort.QuickSort)
end

"""
    mesh_contacts(meshes) -> Vector{Tuple{Int,Int}}
    mesh_contacts(index::MeshContactIndex) -> Vector{Tuple{Int,Int}}

Find all contacts within one collection using the surface intersection rules
of `mesh_contacts(left, right)`. Each pair appears once with `i < j`, in sorted
order. Identical meshes in distinct slots still count as distinct objects.
An index reuses the face boxes prepared in earlier queries.
"""
function mesh_contacts(meshes::AbstractVector)
    cache = Vector{Vector{_ContactBox}}(undef, length(meshes))
    return _contact_pairs(meshes, _contact_meshes(meshes)) do i
        _contact_faces!(cache, meshes, i)
    end
end

"""
    MeshContactIndex(meshes)

Index a one-based vector of triangular 3D meshes for repeated contact queries.
The index copies the vector and shares the mesh objects. Mesh boxes are built
up front. Face boxes are cached on first use. Replace a mesh with
`index[i] = mesh` to refresh its box and invalidate just its face cache.
After editing a shared mesh in place, reassign it in every affected slot.

Queries reuse scratch space. Use separate indices for concurrent tasks.

```julia
index = MeshContactIndex(meshes)
neighbors = mesh_contacts(index, trial; skip=i)
if isempty(neighbors)
    index[i] = trial
end
```
"""
struct MeshContactIndex
    meshes::Vector{GeometryBasics.Mesh{3}}
    boxes::Vector{_ContactBox}
    cache::Vector{Union{Nothing,Vector{_ContactBox}}}
    scratch::Vector{_ContactBox}
end

# Empty surfaces retain their slot with an inverted box that never overlaps.
function _contact_slot!(scratch, i, mesh)
    empty!(scratch)
    _contact_mesh_box!(scratch, i, mesh)
    isempty(scratch) || return pop!(scratch)
    inf = SVector(Inf, Inf, Inf)
    return _ContactBox(i, inf, -inf)
end

function MeshContactIndex(meshes::AbstractVector)
    Base.require_one_based_indexing(meshes)
    stored = GeometryBasics.Mesh{3}[m for m in meshes]
    scratch = _ContactBox[]
    boxes = _ContactBox[_contact_slot!(scratch, i, m) for (i, m) in pairs(stored)]
    cache = Vector{Union{Nothing,Vector{_ContactBox}}}(nothing, length(stored))
    return MeshContactIndex(stored, boxes, cache, scratch)
end

Base.length(index::MeshContactIndex) = length(index.meshes)
Base.getindex(index::MeshContactIndex, i::Integer) = index.meshes[i]

function Base.setindex!(index::MeshContactIndex, mesh::GeometryBasics.Mesh{3}, i::Integer)
    checkbounds(index.meshes, i)
    box = _contact_slot!(index.scratch, Int(i), mesh)
    index.meshes[i] = mesh
    index.boxes[i] = box
    index.cache[i] = nothing
    return index
end

function _contact_cached_faces!(index, i)
    boxes = index.cache[i]
    if isnothing(boxes)
        boxes = _contact_faces(index.meshes[i])
        index.cache[i] = boxes
    end
    return boxes
end

function mesh_contacts(index::MeshContactIndex)
    boxes = sort(index.boxes; by=b -> b.lo[1], alg=Base.Sort.QuickSort)
    return _contact_pairs(index.meshes, boxes) do i
        _contact_cached_faces!(index, i)
    end
end

# A trial is ephemeral. Reuse its face buffer across trials, filling it only
# when the first eligible mesh box is reached.
function _visit_mesh_contacts(visit, index, mesh, skip, allowed)
    iszero(skip) || checkbounds(index.meshes, skip)
    trial = index.scratch
    box = _contact_slot!(trial, 0, mesh)
    box.lo[1] > box.hi[1] && return false
    for other in index.boxes
        j = other.index
        j == skip && continue
        _contact_overlaps(box, other) || continue
        j in allowed && continue
        isempty(trial) && _contact_faces!(trial, mesh)
        cached = _contact_cached_faces!(index, j)
        if _contact_surfaces(mesh, index.meshes[j], trial, cached) && visit(j)
            return true
        end
    end
    return false
end

"""
    mesh_contacts(index::MeshContactIndex, mesh; skip=0, max_contacts=nothing) -> Vector{Int}

Return the sorted indices of the surfaces touching the trial `mesh`. Pass
`skip=i` when testing a replacement for slot `i`. The default tests every slot.
A query leaves the indexed geometry unchanged. A positive integer
`max_contacts` stops the search after that many hits, returning the same
prefix as the unlimited query. For example, use `max_contacts=2` to
distinguish a unique obstacle from two or more.
"""
function mesh_contacts(index::MeshContactIndex, mesh::GeometryBasics.Mesh{3};
    skip::Integer=0, max_contacts=nothing)
    if !isnothing(max_contacts)
        max_contacts isa Integer && !(max_contacts isa Bool) && max_contacts > 0 ||
            throw(ArgumentError("max_contacts must be a positive integer or nothing"))
    end
    result = Int[]
    _visit_mesh_contacts(index, mesh, skip, ()) do j
        push!(result, j)
        return length(result) == max_contacts
    end
    return result
end

"""
    has_mesh_contact(index::MeshContactIndex, mesh; skip=0, allowed=()) -> Bool

Stop at the first contact outside the collection of `allowed` indices, also
ignoring the optional replacement slot `skip`. For example,
`has_mesh_contact(index, trial; skip=i, allowed=neighbors)` checks whether
replacing mesh `i` would create any contacts beyond its known neighbors.
"""
function has_mesh_contact(index::MeshContactIndex, mesh::GeometryBasics.Mesh{3};
    skip::Integer=0, allowed=())
    return _visit_mesh_contacts(_ -> true, index, mesh, skip, allowed)
end
