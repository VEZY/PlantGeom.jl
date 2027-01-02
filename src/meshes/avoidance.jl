const _PivotAngle = NTuple{2,Float64}
const _PIVOT_REST = (0.0, 0.0)

function _pivot_vector(v, label)
    v isa Union{Tuple,AbstractVector} && length(v) == 3 &&
        all(x -> x isa Real && !(x isa Bool) && isfinite(Float64(x)), v) ||
        throw(ArgumentError("$label must contain three finite coordinates"))
    SVector{3,Float64}(v)
end

"""
    OrganPivot(origin; axis=nothing, limit_deg=28)

Allow rotation around the attachment point `origin` in scene coordinates.
Supply a nonzero `axis` to make a one-axis hinge. Otherwise trial axes lie in
the plane perpendicular to the direction from the pivot to the mean vertex
position. The maximum rotation is `limit_deg` degrees in either direction
(0 to 90). Zero locks rotation while still allowing optional blade bending.
Use `nothing` for a completely fixed object in [`avoid_collisions!`](@ref).
"""
struct OrganPivot
    origin::SVector{3,Float64}
    axis::Union{Nothing,SVector{3,Float64}}
    limit_deg::Float64
    function OrganPivot(origin; axis=nothing, limit_deg=28)
        limit_deg isa Real && !(limit_deg isa Bool) && 0 <= limit_deg <= 90 ||
            throw(ArgumentError("limit_deg must be between 0 and 90 degrees"))
        if !isnothing(axis)
            a = _pivot_vector(axis, "axis")
            m = norm(a)
            isfinite(m) && m > 0 || throw(ArgumentError("axis must have nonzero finite length"))
            axis = a / m
        end
        new(_pivot_vector(origin, "origin"), axis, limit_deg)
    end
end

function _check_pivot_angle(a, pivot)
    a isa Union{Tuple,AbstractVector} && length(a) == 2 &&
        all(x -> x isa Real && !(x isa Bool) && isfinite(x), a) ||
        throw(ArgumentError("Expected a pair of finite angles in degrees"))
    angle = (Float64(a[1]), Float64(a[2]))
    if isnothing(pivot)
        angle == _PIVOT_REST || throw(ArgumentError("A fixed organ cannot have a rotation"))
    else
        hypot(angle...) <= pivot.limit_deg + 1e-10 ||
            throw(ArgumentError("Rotation exceeds the pivot limit"))
        isnothing(pivot.axis) || iszero(angle[2]) ||
            throw(ArgumentError("Use (angle, 0) for a hinge"))
    end
    angle
end

function _pivot_step(x)
    x isa Real && !(x isa Bool) && 0 <= x <= Inf ||
        throw(ArgumentError("step_deg must be nonnegative"))
    Float64(x)
end

"""
    pivot_angles(pivot; previous=(0,0), step_deg=Inf, refine=false)

Return deterministic pairs of rotation parameters in degrees for an
[`OrganPivot`](@ref). Bound their length by the pivot limit and their distance
from `previous` by `step_deg`. A hinge uses only the first parameter.
Use this sampler when a model has its own objective for ranking poses.
"""
function pivot_angles(pivot::OrganPivot; previous=_PIVOT_REST, step_deg=Inf, refine=false)
    previous = _check_pivot_angle(previous, pivot)
    step = _pivot_step(step_deg)
    limit = pivot.limit_deg
    iszero(step) && return [previous]
    iszero(limit) && return [_PIVOT_REST]
    magnitude = hypot(previous...)
    factor = magnitude <= step ? 0. : 1 - step/magnitude
    options = _PivotAngle[previous, previous .* factor]
    for r in range(0., limit; length=1+max(1,ceil(Int,limit/2)))
        for (u,v) in ((1.,0.),(-1.,0.),(0.,1.),(0.,-1.),(.8,.6),(.8,-.6),(-.8,.6),(-.8,-.6))
            !isnothing(pivot.axis) && v != 0 && continue
            angle = (r*u,r*v)
            hypot((angle .- previous)...) <= step + 1e-10 && push!(options, angle)
            if 0 < magnitude && r <= step
                nearby = previous .+ angle
                hypot(nearby...) <= limit + 1e-10 && push!(options, nearby)
            end
        end
    end
    sort!(unique!(options); by=a -> hypot(a...) + 0.6 * hypot((a .- previous)...))
    if refine && isinf(step) && isnothing(pivot.axis)
        for radius in range(0., limit; length=1+max(1,ceil(Int,limit/3)))[2:end]
            for direction in 22.5:45:337.5
                push!(options, radius .* sincosd(direction))
            end
        end
        sort!(options; by=a->hypot(a...))
    end
    options
end

# Build the frame once from the input mesh. Successful moves never change the
# reference geometry or the meaning of an angle in later passes.
function _pivot_frame(pivot, mesh)
    u = SVector(1.,0.,0.)
    v = SVector(0.,1.,0.)
    isnothing(pivot) && return (u,v)
    !isnothing(pivot.axis) && return (pivot.axis, zero(v))
    points = GeometryBasics.coordinates(mesh)
    isempty(points) && return (u,v)
    d = zero(u)
    for p in points
        d += _svec3(p) - pivot.origin
    end
    if iszero(norm(d))
        d = _svec3(first(points)) - pivot.origin
        iszero(norm(d)) && return (u,v)
    end
    d /= norm(d)
    side = cross(abs(d[3]) < 0.95 ? SVector(0.,0.,1.) : v, d)
    side /= norm(side)
    return (side, cross(d, side))
end

function _pivot_transform(pivot, frame, a)
    amount = hypot(a...)
    if iszero(amount)
        return AffineMap(SMatrix{3,3,Float64,9}(I), SVector(0.,0.,0.))
    end
    axis = (a[1] * frame[1] + a[2] * frame[2]) / amount
    r = SMatrix{3,3,Float64,9}(RotMatrix(AngleAxis(deg2rad(amount), axis...)))
    return AffineMap(r, pivot.origin - r * pivot.origin)
end

function _pivot_mesh(mesh, transform)
    points = GeometryBasics.coordinates(mesh)
    q = GeometryBasics.Point{3,Float64}[transform(_svec3(p)) for p in points]
    GeometryBasics.Mesh(q, GeometryBasics.faces(mesh))
end

# Only negative results are cached. Moved blockers invalidate their own
# witnesses. An empty witness list means the static admissibility test failed.
function _still_blocked(search, i, angle, limit, neighbors=nothing; ignore=0)
    witnesses = get(search.rejected[i], angle, nothing)
    isnothing(witnesses) && return false
    isempty(witnesses) && return true
    n = 0
    for (j, version) in witnesses
        (j == ignore || search.versions[j] != version) && continue
        !isnothing(neighbors) && !(j in neighbors) && return true
        n += 1
        n >= limit && return true
    end
    false
end

function _pivot_trial(search, i, a)
    mesh = search.pose(i, a)
    search.admissible(i, mesh) && return mesh
    search.rejected[i][a] = Tuple{Int,Int}[]
    nothing
end

# Procedural callbacks may lend scratch buffers until their next invocation.
function _retain_pose(search, mesh)
    search.borrowed || return mesh
    GeometryBasics.Mesh(copy(GeometryBasics.coordinates(mesh)), copy(GeometryBasics.faces(mesh)))
end

function _trial_hits(search, i, a, mesh, limit)
    hits = mesh_contacts(search.index, mesh; skip=i, max_contacts=limit)
    if !isempty(hits)
        search.rejected[i][a] = [(j, search.versions[j]) for j in hits]
    end
    hits
end

function _accept_pose!(search, i, mesh, angle)
    search.index[i] = mesh
    search.versions[i] += 1
    search.angles[i] = angle
    nothing
end

function _pivot_candidates(search, i; refine=false)
    pivot_angles(search.pivots[i]; previous=search.previous[i], step_deg=search.step, refine)
end

function _fit_neighbours!(search, adjacent, i, refine)
    neighbours = adjacent[i]
    best = neighbours
    angle = search.angles[i]
    selected = nothing
    limits = search.limits
    score = length(neighbours) + _motion_cost(limits, i, search.index[i])
    for a in _pivot_candidates(search, i; refine)
        a == search.angles[i] && continue
        limit = iszero(limits.weight) ? length(best) : length(neighbours)
        _still_blocked(search, i, a, limit, neighbours) && continue
        mesh = _pivot_trial(search, i, a)
        isnothing(mesh) && continue
        motion = _motion_cost(limits, i, mesh)
        motion < score || continue
        hits = _trial_hits(search, i, a, mesh, limit)
        length(hits) < limit && all(j -> j in neighbours, hits) || continue
        length(hits) + motion < score || continue
        selected, angle, best = _retain_pose(search, mesh), a, hits
        score = length(hits) + motion
        iszero(score) && break
    end
    isnothing(selected) && return false
    _accept_pose!(search, i, selected, angle)
    for j in neighbours
        j in best || filter!(!=(i), adjacent[j])
    end
    adjacent[i] = best
    true
end

# Save poses blocked by exactly one mobile neighbour. Moving both is only
# allowed when both are clear of all other meshes and each other.
function _blocked_trials(search, i)
    options = Dict{Int,Vector{NamedTuple}}()
    for a in _pivot_candidates(search, i)
        a == search.angles[i] && continue
        _still_blocked(search, i, a, 2) && continue
        mesh = _pivot_trial(search, i, a)
        isnothing(mesh) && continue
        hits = _trial_hits(search, i, a, mesh, 2)
        length(hits) == 1 && search.mobile[only(hits)] || continue
        candidates = get!(Vector{NamedTuple}, options, only(hits))
        push!(candidates, (;mesh=_retain_pose(search, mesh), angle=a,
                           cost=_motion_cost(search.limits, i, mesh)))
    end
    options
end

function _find_partner(search, j, i, left, score)
    # This joint move clears every incident contact, counting a shared pair once.
    sort!(left; by=v -> v.cost)
    first(left).cost < score || return nothing
    alternatives = MeshContactIndex([v.mesh for v in left])
    best = nothing
    for a in _pivot_candidates(search, j)
        a == search.angles[j] && continue
        _still_blocked(search, j, a, 1; ignore=i) && continue
        mesh = _pivot_trial(search, j, a)
        isnothing(mesh) && continue
        cost = _motion_cost(search.limits, j, mesh)
        cost + first(left).cost < score || continue
        has_mesh_contact(search.index, mesh; skip=j, allowed=(i,)) && continue
        touching = mesh_contacts(alternatives, mesh)
        k = findfirst(k -> !(k in touching), eachindex(left))
        isnothing(k) && continue
        cost + left[k].cost < score || continue
        score = cost + left[k].cost
        best = (left[k], (;mesh=_retain_pose(search, mesh), angle=a))
        iszero(score) && break
    end
    best
end

function _unblock!(search, adjacent, i)
    options = _blocked_trials(search, i)
    order = sort!(collect(keys(options)); by=j -> (hypot(options[j][1].angle...), j))
    for j in order
        hits = length(adjacent[i]) + length(adjacent[j]) - (i in adjacent[j])
        score = hits + _motion_cost(search.limits, i, search.index[i]) +
                       _motion_cost(search.limits, j, search.index[j])
        pair = _find_partner(search, j, i, options[j], score)
        isnothing(pair) && continue
        for (k,v) in zip((i,j), pair)
            _accept_pose!(search, k, v.mesh, v.angle)
            for h in adjacent[k]
                filter!(!=(k), adjacent[h])
            end
            empty!(adjacent[k])
        end
        break
    end
end

# Resolve solid obstacles before surface pairs. Among the first few clear
# orientations prefer the ones introducing the fewest new neighbours.
function _protect_pose!(search, i, balls, admissible)
    initial = search.index[i]
    if search.previous[i] == _PIVOT_REST && search.angles[i] == _PIVOT_REST &&
            !has_mesh_contact(initial, balls)
        return
    end
    best = (typemax(Int), Inf, true, typemax(Int), typemax(Int))
    previous_neighbors = Int[]
    clear = 0
    selected = nothing
    angle = search.angles[i]
    options = _pivot_candidates(search, i)
    # A procedural input may lie between samples. If the step permits it,
    # keep that option so a clear starting pose cannot lose to a penetration.
    if hypot((angle .- search.previous[i])...) <= search.step && !(angle in options)
        pushfirst!(options, angle)
    end
    for a in options
        mesh = a == search.angles[i] ? initial : search.pose(i, a)
        admissible(i, mesh) || continue
        n, depth = contact_penalty(mesh, balls)
        # A boundary contact has zero penetration but is not yet clear.
        tangent = n == 0 && has_mesh_contact(mesh, balls)
        added, total = 0, 0
        if n == 0 && !tangent && a != _PIVOT_REST && search.step != 0
            if clear == 0
                previous_neighbors = mesh_contacts(search.index, initial; skip=i)
            end
            adjacent = mesh_contacts(search.index, mesh; skip=i)
            added = count(j -> !(j in previous_neighbors), adjacent)
            total = length(adjacent)
            clear += 1
        end
        score = (n, depth, tangent, added, total)
        if score < best
            selected, best, angle = _retain_pose(search, mesh), score, a
            n == 0 && !tangent && added == 0 && break
        end
        clear >= 6 && break
    end
    if !isnothing(selected) && angle != search.angles[i]
        _accept_pose!(search, i, selected, angle)
    end
end

function _pivot_sweeps!(search, contacts, passes)
    adjacent = [Int[] for _ in 1:length(search.index)]
    for (i,j) in contacts
        push!(adjacent[i], j)
        push!(adjacent[j], i)
    end
    for pass in 1:passes
        changed = false
        for i in sortperm(adjacent; by=length, rev=true)
            search.mobile[i] && !isempty(adjacent[i]) || continue
            changed |= _fit_neighbours!(search, adjacent, i, pass > 1)
        end
        changed || break
    end
    if passes >= 2
        for i in sortperm(adjacent; by=length, rev=true)
            search.mobile[i] && !isempty(adjacent[i]) || continue
            _unblock!(search, adjacent, i)
        end
    end
end

function _pivot_inputs(index, pivots, samples)
    n = length(index)
    Base.require_one_based_indexing(pivots)
    length(pivots) == n || throw(DimensionMismatch("Supply one pivot or nothing per mesh"))
    all(p -> isnothing(p) || p isa OrganPivot, pivots) ||
        throw(ArgumentError("Use OrganPivot for a mobile organ and nothing for a fixed one"))
    if samples isa AbstractVector
        Base.require_one_based_indexing(samples)
        length(samples) == n || throw(DimensionMismatch("Supply one section size per mesh"))
    elseif !isnothing(samples) && !(samples isa Integer)
        throw(ArgumentError("Expected an integer or vector of section sizes"))
    end
    widths = zeros(Int, n)
    for i in 1:n
        width = samples isa AbstractVector ? samples[i] : something(samples, 0)
        width isa Integer && !(width isa Bool) &&
            (width == 0 || (3 <= width <= typemax(Int) && isodd(width))) ||
            throw(ArgumentError("Mesh $i needs zero or an odd section size of at least three"))
        isnothing(pivots[i]) && continue
        keys(GeometryBasics.vertex_attributes(index[i])) == (:position,) ||
            throw(ArgumentError("Use position-only triangles for mobile mesh $i"))
        if width > 0
            lamina_metrics(index[i]; samples_per_section=width)
            widths[i] = width
        end
    end
    widths
end

function _pivot_angles_input(angles, pivots)
    isnothing(angles) && return fill(_PIVOT_REST, length(pivots))
    angles isa AbstractVector || throw(ArgumentError("Supply a vector of angle pairs"))
    Base.require_one_based_indexing(angles)
    length(angles) == length(pivots) || throw(DimensionMismatch("Expected one angle pair per mesh"))
    _PivotAngle[_check_pivot_angle(angles[i], pivots[i]) for i in eachindex(pivots)]
end

"""
    avoid_collisions!(index::MeshContactIndex, pivots; passes=2, step_deg=Inf, protected=nothing,
        admissible=(i, mesh) -> true, samples_per_section=nothing,
        stiffness=nothing, previous=nothing, max_angle=π/3, max_strain=0.25,
        max_displacement=Inf, movement_weight=0,
        pose=nothing, initial_angles=nothing, previous_angles=nothing)

Reorient contacting organs in a common coordinate system. Supply one
[`OrganPivot`](@ref) per mobile mesh and `nothing` for each fixed one.
Mobile meshes must have positions only. Read updated meshes from `index[i]`.
The input vertex arrays stay unchanged.

```julia
index = MeshContactIndex([blade, support])
fit = avoid_collisions!(index, [OrganPivot(insertion; limit_deg=25), nothing])
corrected = index[1]
```

Optional `protected` is a vector of [`ContactSphere`](@ref) volumes. An
initial priority pass minimizes the number and depth of penetrations, even
if it has to introduce a surface pair. This pass also runs with `passes=0`.
The returned `obstructed` lists meshes still touching or inside these volumes,
including tangencies. Keep the meshes represented by these volumes outside
the index to avoid counting self-contacts. Every later proposal must clear
all volumes.

Search small rotations first. Two or more surface passes also try simultaneous
moves of two neighbours. Set `passes=0` to skip this search. `step_deg`
bounds a change in the two rotation parameters. The optional predicate
`admissible(i, mesh)` must be a pure check against additional static
constraints. It can veto a trial at either stage. After the priority pass,
only changes that remove contacts without adding new pairs are accepted.
The search checks discrete poses. Intersection along a path is possible.

To apply local bending after the pivots, supply an odd `samples_per_section`
as in [`relax_laminae!`](@ref). A vector allows a different width per slot
and zero for rigid surfaces. Fixed slots never bend. `stiffness`, `previous`
and `max_angle` (radians) refer only to bending.

Use `max_displacement` for the maximum travel of **any vertex** from its
input position, including both rotation and bending. Express it as a fraction
of midrib length on a blade strip, or of the input bounding box diagonal on
a rigid mesh without a section width. For example, 0.1 means 10%. A custom
pose must preserve vertex correspondence when measuring displacement.
`max_strain` in [0, 1) bounds the fractional change in each triangle edge
during local bending. A scalar or a vector in slot order is accepted for
each of `max_angle`, `max_displacement` and `max_strain`.

With `movement_weight=0`, prefer resolving more surface contacts. For a
positive weight, a surface correction must also reduce the number of pairs
plus `movement_weight * sum(dᵢ²)`, where dᵢ is each organ's largest vertex
displacement divided by its reference length. At weight 100, moving a single
blade by 10% costs one pair. This local heuristic may leave contacts. Protecting
volumes takes priority over this score, subject to the hard displacement limit.

The result gives sorted pairs `initial` and `remaining`, sorted indices
`rotated`, `bent` and their union `moved`, and `angles_deg` in slot order.
`transforms[i]` maps companion points through the rigid pivot alone.
For a custom procedural `pose(i, (u,v))` returning a position-only mesh,
`transforms` is `nothing`. The callback must rebuild from an unchanged
reference and may reuse buffers between calls. In that case `initial_angles`
describe the input meshes and `previous_angles` define the centre of the
angular step bound. Both are vectors of pairs in degrees, defaulting to zero.
"""
function avoid_collisions!(index::MeshContactIndex, pivots::AbstractVector;
        passes=2, step_deg=Inf, protected=nothing, admissible=(i, mesh) -> true,
        samples_per_section=nothing, stiffness=nothing, previous=nothing, max_angle=π/3,
        max_strain=0.25, max_displacement=Inf, movement_weight=0,
        pose=nothing, initial_angles=nothing, previous_angles=nothing)
    passes isa Integer && !(passes isa Bool) && 0 <= passes <= typemax(Int) ||
        throw(ArgumentError("passes must be a nonnegative integer"))
    step = _pivot_step(step_deg)
    widths = _pivot_inputs(index, pivots, samples_per_section)
    if isnothing(samples_per_section) && (!isnothing(stiffness) || !isnothing(previous))
        throw(ArgumentError("Provide samples_per_section to enable local bending"))
    end
    if isnothing(pose) && (!isnothing(initial_angles) || !isnothing(previous_angles))
        throw(ArgumentError("Absolute angle histories require a procedural pose callback"))
    end
    angles = _pivot_angles_input(initial_angles, pivots)
    prior = _pivot_angles_input(previous_angles, pivots)
    slots = eachindex(pivots)
    limits = _motion_limits(index, widths, findall(isnothing, pivots), max_angle, max_strain,
                            max_displacement, movement_weight)
    # Work in a private index. In particular, a failed callback or an invalid
    # bending profile must not leave the caller with a half-updated scene.
    work = MeshContactIndex(index.meshes)
    initial = mesh_contacts(work)
    frames = isnothing(pose) ? [_pivot_frame(pivots[i], index[i]) for i in slots] : nothing
    rigid(i, a) = _pivot_mesh(index[i], _pivot_transform(pivots[i], frames[i], a))
    versions = zeros(Int, length(index))
    if !isnothing(protected) && !(protected isa AbstractVector{ContactSphere})
        throw(ArgumentError("protected must be a vector of ContactSphere volumes"))
    end
    permitted(i, mesh) = _within_budget(limits, i, mesh) && admissible(i, mesh)
    safe(i, mesh) = admissible(i, mesh) &&
        (isnothing(protected) || !has_mesh_contact(mesh, protected))
    allowed(i, mesh) = _within_budget(limits, i, mesh) && safe(i, mesh)
    if !isnothing(protected) || (passes > 0 && step > 0 && !isempty(initial))
        mobile = [!isnothing(pivots[i]) && pivots[i].limit_deg > 0 && limits.cap[i] > 0
                  for i in slots]
        rejected = [Dict{_PivotAngle,Vector{Tuple{Int,Int}}}() for _ in slots]
        search = (;index=work, pivots, mobile, angles, previous=prior, step, versions,
                  rejected, limits, admissible=allowed, pose=something(pose, rigid), borrowed=!isnothing(pose))
        if !isnothing(protected)
            for i in slots
                mobile[i] && _protect_pose!(search, i, protected, permitted)
            end
        end
        if passes > 0 && step > 0
            contacts = isnothing(protected) ? initial : mesh_contacts(work)
            _pivot_sweeps!(search, contacts, passes)
        end
    end
    rotated = findall(!iszero, versions)
    if !isnothing(samples_per_section)
        fit = _relax_laminae!(work, widths, findall(iszero, widths), limits, safe,
                              stiffness, previous)
        remaining, bent = fit.remaining, fit.moved
    else
        remaining = isempty(rotated) ? copy(initial) : mesh_contacts(work)
        bent = Int[]
    end
    transforms = isnothing(pose) ?
        [_pivot_transform(pivots[i], frames[i], angles[i]) for i in slots] : nothing
    obstructed = isnothing(protected) ? Int[] :
        Int[i for i in slots if has_mesh_contact(work[i], protected)]
    moved = sort!(union(rotated, bent))
    for i in moved
        index[i] = work[i]
    end
    return (;initial, remaining, rotated, bent, moved, angles_deg=angles, transforms, obstructed)
end
