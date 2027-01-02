# The two stages share an immutable reference pose. A second rotation or a
# subsequent bend must not reset the displacement budget.
function _organ_limits(x, n, label, valid)
    if x isa AbstractVector
        Base.require_one_based_indexing(x)
        length(x) == n || throw(DimensionMismatch("Expected one $label per organ"))
    end
    check(y) = y isa Real && !(y isa Bool) && valid(Float64(y))
    (x isa AbstractVector ? all(check, x) : check(x)) ||
        throw(ArgumentError("Invalid $label"))
    return x isa AbstractVector ? Float64[y for y in x] : fill(Float64(x), n)
end

function _reference_length(mesh, width)
    p = GeometryBasics.coordinates(mesh)
    if width > 0
        length(p) % width == 0 || throw(ArgumentError("Expected complete blade sections"))
        mid = width ÷ 2 + 1
        return sum(k -> norm(_svec3(p[k]) - _svec3(p[k-width])),
                   mid+width:width:length(p); init=0.0)
    end
    # A rigid mesh need not have an identifiable midrib.
    isempty(p) && return 0.0
    lo = hi = _svec3(first(p))
    for x in p
        lo, hi = min.(lo, _svec3(x)), max.(hi, _svec3(x))
    end
    return norm(hi - lo)
end

function _motion_limits(index, widths, fixed, max_angle, max_strain, max_displacement,
                        movement_weight)
    n = length(index)
    angle = _organ_limits(max_angle, n, "max_angle in [0, π/2]", x -> 0 <= x <= pi/2)
    strain = _organ_limits(max_strain, n, "max_strain in [0, 1)", x -> 0 <= x < 1)
    cap = _organ_limits(max_displacement, n, "nonnegative max_displacement", x -> x >= 0)
    movement_weight isa Real && !(movement_weight isa Bool) &&
        0 <= Float64(movement_weight) < Inf ||
        throw(ArgumentError("movement_weight must be finite and nonnegative"))
    weight = Float64(movement_weight)
    scales = zeros(n)
    for i in 1:n
        (iszero(weight) && isinf(cap[i]) || i in fixed) && continue
        scales[i] = _reference_length(index[i], widths[i])
    end
    return (; angle, strain, cap, weight, scales, reference=copy(index.meshes))
end

function _peak_motion2(source, trial)
    p, q = GeometryBasics.coordinates(source), GeometryBasics.coordinates(trial)
    length(p) == length(q) || throw(DimensionMismatch("A pose needs matching vertices"))
    peak = 0.0
    for k in eachindex(p, q)
        delta = _svec3(q[k]) - _svec3(p[k])
        peak = max(peak, dot(delta, delta))
    end
    return peak
end

function _within_budget(limits, i, mesh)
    isinf(limits.cap[i]) && return true
    _peak_motion2(limits.reference[i], mesh) <= (limits.cap[i] * limits.scales[i])^2
end

function _motion_cost(limits, i, mesh)
    iszero(limits.weight) && return 0.0
    d2 = _peak_motion2(limits.reference[i], mesh)
    iszero(d2) && return 0.0
    return limits.weight * (d2 / limits.scales[i]^2)
end

# Contact locations are material row indices, independent of world orientation.
function _first_contact_row(left, right, lb, rb, n)
    lp, lf = GeometryBasics.coordinates(left), GeometryBasics.faces(left)
    rp, rf = GeometryBasics.coordinates(right), GeometryBasics.faces(right)
    firstrow = length(lp) ÷ n
    _contact_face_pairs(lb, rb) do a, b
        f = lf[a.index]
        row = (Int(minimum(f)) - 1) ÷ n
        if row < firstrow && _contact_triangles(a, b, _contact_vertices(lp, f),
                                                _contact_vertices(rp, rf[b.index]))
            firstrow = row
        end
        return firstrow == 0
    end
    return firstrow
end

function _blade_self_contact(mesh, boxes)
    p, fs = GeometryBasics.coordinates(mesh), GeometryBasics.faces(mesh)
    return _contact_face_pairs(boxes, boxes) do a, b
        a.index < b.index || return false
        f, g = fs[a.index], fs[b.index]
        any(i -> i in g, f) && return false
        return _contact_triangles(a, b, _contact_vertices(p, f), _contact_vertices(p, g))
    end
end

# Restore one-sided area by a small width correction on mobile rows only.
# Work with the varying part of the area to condition short, distal bends.
function _restore_blade_area!(q, fs, n, start, target)
    first = (start + 1) * n + 1
    width = 1.0
    for _ in 1:8
        area = mobile = 0.0
        for f in fs
            a, b, c = _contact_vertices(q, f)
            da = norm(cross(b-a, c-a)) * 0.5
            area += da
            maximum(f) >= first && (mobile += da)
        end
        abs(area - target) <= 1e-9 * target && return true
        mobile > 0 || return false
        scale = 1 + (target - area) / mobile
        width *= scale
        abs(width - 1) <= 0.03 || return false
        for k in first:n:length(q)
            mid = q[k + n ÷ 2]
            for i in k:k+n-1
                q[i] = mid + scale * (q[i] - mid)
            end
        end
    end
    return false
end

# Added bend and twist, measured against the undeformed pose. The terminal
# curl leaves the distal tangent rotated instead of straightening it again.
@inline function _section_angle(t, mode, angle)
    mode === :curl && return angle * sinpi(min(t, 1) / 2)
    mode === :twist && return angle * sinpi(min(t / 2, 1))^2
    return angle * sinpi(min(t, mode === :arch ? 2 : 1))
end

# Unit changes in material frames. Compare adjacent directions so that a
# rigid turn or translation of a whole leaf between frames costs nothing.
function _section_turns(points, n, row)
    k = row*n + 1
    j = k + n ÷ 2
    tangent = _organ_unit(points[j] - points[j-n])
    previous = _organ_unit(points[j-n] - points[j-2n])
    axis = _organ_unit(points[k+n-1] - points[k])
    side = _organ_unit(points[k-1] - points[k-n])
    bend = atan(dot(axis, cross(previous,tangent)), dot(previous,tangent))
    twist = atan(dot(tangent, cross(side,axis)), dot(side,axis))
    return bend, twist
end

function _elastic_profile(mesh, n, i, stiffness, previous)
    p = GeometryBasics.coordinates(mesh)
    steps = length(p) ÷ n - 1
    prior = isnothing(previous) ? nothing : previous[i]
    remembered = !isnothing(prior) && length(prior) == length(p)
    weights = zeros(steps)
    changes = zeros(2, steps)
    for row in 2:steps
        j = row*n + 1 + n ÷ 2
        ds = (norm(p[j]-p[j-n]) + norm(p[j-n]-p[j-2n])) / 2
        ds > 0 || throw(ArgumentError("Elastic bending requires nonzero midrib intervals"))
        rigidity = stiffness(i, (row-1)/steps)
        rigidity isa Real && isfinite(rigidity) && rigidity > 0 ||
            throw(ArgumentError("Expected finite positive section stiffness"))
        weights[row] = rigidity / (2ds)
        isfinite(weights[row]) || throw(ArgumentError("Invalid stiffness per unit length"))
        if remembered
            old = _section_turns(prior, n, row)
            rest = _section_turns(p, n, row)
            for d in 1:2
                delta = rem2pi(old[d]-rest[d], RoundNearest)
                isfinite(delta) && (changes[d,row] = delta)
            end
        end
    end
    return (;weights, changes, memory=remembered ? 0.2 : 0.0)
end

# Discrete strain energy. The optional history penalty is relative to the
# unchanged candidate, so the constant part of (turn - old_turn)^2 cancels.
function _elastic_cost(profile, start, span, mode, angle)
    twist = mode === :twist
    value = last = 0.0
    for row in start+1:length(profile.weights)
        theta = _section_angle((row-start-0.5)/span, mode, angle)
        turn = theta - last
        old = profile.changes[twist ? 2 : 1, row]
        value += profile.weights[row] * (turn^2 + profile.memory * turn * (turn - 2old))
        last = theta
    end
    return twist ? 0.4value : value
end

# Apply a smooth pulse of tangent rotation up to the contact. A second,
# opposite lobe can bring the distal blade back towards its original path.
function _bend_strip(mesh, n, area, start, span, mode, angle, strain)
    p = GeometryBasics.coordinates(mesh)
    fs = GeometryBasics.faces(mesh)
    q = collect(_OrganPoint, p)
    for row in start+1:length(p)÷n-1
        k = row * n + 1
        mid = k + n ÷ 2
        t = (row - start - 0.5) / span
        θ = _section_angle(t, mode, angle)
        axis = _OrganVector(p[k+n-1]) - _OrganVector(p[k])
        if mode == :twist
            axis = _OrganVector(p[mid]) - _OrganVector(p[mid-n])
        end
        iszero(norm(axis)) && return nothing
        u = _organ_unit(axis)
        s, c = sincos(θ)
        turn(v) = c*v + s*cross(u,v) + (1-c)*dot(u,v)*u
        link = _OrganVector(p[mid]) - _OrganVector(p[mid-n])
        rib = mode == :twist ? _OrganPoint(p[mid]) : q[mid-n] + turn(link)
        for i in k:k+n-1
            q[i] = rib + turn(_OrganVector(p[i]) - _OrganVector(p[mid]))
        end
    end
    _restore_blade_area!(q, fs, n, start, area) || return nothing
    # Total area alone cannot detect excessive local stretch or collapse.
    for f in fs
        a, b, c = _contact_vertices(q, f)
        x, y, z = _contact_vertices(p, f)
        for (u,v) in ((a-b,x-y),(b-c,y-z),(c-a,z-x))
            (1 - strain)^2 * dot(v,v) <= dot(u,u) <= (1 + strain)^2 * dot(v,v) || return nothing
        end
    end
    return GeometryBasics.Mesh(q, fs)
end

const _NO_BEND = (start=0, span=1, mode=:lift, angle=0.0, cost=0.0, motion=0.0)

# Every trial is computed from the undeformed strip, never from a previous trial.
function _bend_options(index, i, neighbors, n, area, limits, admissible, profile)
    mesh = index[i]
    steps = length(GeometryBasics.coordinates(mesh)) ÷ n - 1
    hit = minimum(_first_contact_row(mesh, index[j], _contact_cached_faces!(index,i),
                  _contact_cached_faces!(index,j), n) for j in neighbors) + 1
    options = [_NO_BEND]
    shapes = GeometryBasics.Mesh{3}[mesh]
    baseline = _motion_cost(limits, i, mesh)
    local_start = max(1, hit - max(3, steps ÷ 3))
    early_start = max(1, hit ÷ 3)
    windows = ((local_start, max(3, hit - local_start)),
               (early_start, max(3, hit - early_start)), (1, max(3, steps ÷ 2)),
               (max(1, hit-2), 5), (max(1, hit), 6))
    modes = isnothing(profile) ? (:arch, :lift, :twist) : (:arch, :lift, :twist, :curl)
    for (start, span) in unique(windows)
        for mode in modes
            mode == :arch && start + span >= steps && continue
            for scale in (0.05, 0.12, 0.225, 0.375, 0.5, 0.75, 1.0), sign in (-1, 1)
                angle = sign * scale * limits.angle[i]
                trial = _bend_strip(mesh, n, area, start, span, mode, angle, limits.strain[i])
                isnothing(trial) && continue
                _within_budget(limits, i, trial) && admissible(i, trial) || continue
                has_mesh_contact(index, trial; skip=i, allowed=neighbors) && continue
                _blade_self_contact(trial, _contact_faces(trial)) && continue
                # Prefer small angles, a short mobile section and distal recovery.
                cost = if isnothing(profile)
                    angle^2 * ((steps - start) / steps)^4 * (mode == :arch ? 1.0 : 1.1)
                else
                    _elastic_cost(profile, start, span, mode, angle)
                end
                motion = _motion_cost(limits, i, trial) - baseline
                push!(options, (; start, span, mode, angle, cost, motion))
                push!(shapes, trial)
            end
        end
    end
    return options, MeshContactIndex(shapes)
end

function _bend_pair(a, k, b, l)
    _contact_overlaps(a.boxes[k], b.boxes[l]) || return false
    return _contact_surfaces(a[k], b[l], _contact_cached_faces!(a,k), _contact_cached_faces!(b,l))
end

# Score a complete configuration at every step. Unvisited blades keep their
# original shape. With just two blades all combinations are considered.
function _bend_group!(index, group, adj, widths, areas, fixed, limits, admissible, profiles)
    sort!(group; by=i -> (i in fixed ? 0 : 1, -length(adj[i]), i))
    initial = sum(i -> length(adj[i]), group) ÷ 2
    states = [(hits=initial, motion=0.0, cost=0.0, choices=Int[])]
    pools = MeshContactIndex[]
    params = Vector{typeof(_NO_BEND)}[]
    for (r, i) in pairs(group)
        if i in fixed || iszero(limits.angle[i]) || iszero(limits.cap[i])
            opts, pool = [_NO_BEND], MeshContactIndex([index[i]])
        else
            opts, pool = _bend_options(index, i, adj[i], widths[i], areas[i], limits,
                                       admissible, get(profiles,i,nothing))
        end
        push!(pools, pool)
        push!(params, opts)
        next = empty(states)
        # Motion is charged relative to the pose entering the bend stage.
        # The original elastic/geometric cost breaks ties between scores.
        final = r == length(group)
        best = (Inf, Inf)
        future = [count(j -> _bend_pair(pool, k, index, j), @view group[r+1:end])
                  for k in eachindex(opts)]
        for state in states
            old = future[1] + count(s -> _bend_pair(pool, 1, pools[s], state.choices[s]),
                                    eachindex(state.choices))
            for k in eachindex(opts)
                cost = state.cost + opts[k].cost
                motion = state.motion + opts[k].motion
                hits = state.hits - old + future[k]
                final && (hits + motion, cost) >= best && continue
                legal = true
                for (s, l) in pairs(state.choices)
                    _bend_pair(pool, k, pools[s], l) || continue
                    if group[s] ∉ adj[i]
                        legal = false
                        break
                    end
                    hits += 1
                end
                legal || continue
                if final
                    (hits + motion, cost) < best || continue
                    best = (hits + motion, cost)
                    empty!(next)
                end
                push!(next, (;hits, motion, cost, choices=[state.choices; k]))
            end
        end
        sort!(next; by=x -> (x.hits + x.motion, x.cost))
        states = length(group) == 2 ? next : resize!(next, min(12, length(next)))
    end
    winner = first(states)
    winner.hits < initial && winner.hits + winner.motion < initial || return Int[]
    return _apply_bends!(index, group, adj, widths, areas, limits, admissible, pools, params, winner)
end

function _apply_bends!(index, group, adj, widths, areas, limits, admissible, pools, params, best)
    moved = Int[]
    for (r, k) in pairs(best.choices)
        k == 1 && continue
        i = group[r]
        push!(moved, i)
        index[i] = pools[r][k]
    end
    # Approach the obstacle from the safe side. Recheck all constraints at
    # every trial, including other components and already refined neighbors.
    for (r, k) in pairs(best.choices)
        k == 1 && continue
        i = group[r]
        allowed = mesh_contacts(index, index[i]; skip=i)
        opt = params[r][k]
        original = pools[r][1]
        budget = _motion_cost(limits, i, index[i])
        if _motion_cost(limits, i, original) <= budget &&
           !has_mesh_contact(index, original; skip=i, allowed)
            index[i] = original
            filter!(!=(i), moved)
            continue
        end
        low, high = 0.0, opt.angle
        for _ in 1:10
            angle = (low + high) / 2
            trial = _bend_strip(original, widths[i], areas[i], opt.start, opt.span, opt.mode,
                                angle, limits.strain[i])
            if !isnothing(trial) && _within_budget(limits, i, trial) &&
               _motion_cost(limits, i, trial) <= budget && admissible(i, trial) &&
               !has_mesh_contact(index, trial; skip=i, allowed) &&
               !_blade_self_contact(trial, _contact_faces(trial))
                high = angle
                index[i] = trial
            else
                low = angle
            end
        end
    end
    return moved
end

"""
    relax_laminae!(index::MeshContactIndex; samples_per_section, fixed=Int[],
                   max_angle=π/3, max_strain=0.25, max_displacement=Inf,
                   movement_weight=0, admissible=(i, mesh) -> true,
                   stiffness=nothing, previous=nothing)

Bend intersecting blades locally, keeping the first two sections fixed. Return
`(; initial, moved, remaining)` with sorted contact pairs and changed indices.
Read the resulting shapes from `index[i]`. Replacements have Float64 positions.
The original meshes and face connectivity stay intact.

Use position-only blade strips as in [`lamina_metrics`](@ref). Pass one odd
section size or a vector of sizes in index order. Indices in `fixed` may hold
arbitrary triangular surfaces. Use `admissible(i, mesh)` to veto a deformed
blade against additional, static obstacles such as fruit volumes. The callback
must leave the index and its arguments unchanged.

Set `max_displacement` as a fraction of midrib length and `max_strain` as the
allowed fractional change in any edge length. Both accept one number or a
vector in mesh order, as does `max_angle`. For example, `max_displacement=0.05`
keeps every vertex within 5% of the midrib length of its initial position.
A positive `movement_weight` lets the search leave costly contacts unresolved.
See [`avoid_collisions!`](@ref) for the score.

With `stiffness=nothing`, ties in score favour small local rotations.
Pass `stiffness=(i,s) -> ...` for a positive relative flexural rigidity at
material coordinate `s` (0 at insertion, 1 at the tip). This adds terminal
curls and ranks equally successful candidates by discrete deformation energy.
The torsional rigidity defaults to 0.4 times the flexural rigidity. Optional
`previous` holds a vector of positions or `nothing` per blade in index order.
Use the same material sampling. Different vertex counts disable history for
that blade. A weak penalty favours continuity with the last bend and twist.

By default, the search prefers fewer contacting pairs, then lower cost. It
tries lifts, arches and twists up to `max_angle` radians (0 to π/2) and
preserves midrib segment lengths and total blade area. Some pairs may remain.
This geometric fit does not estimate forces or guarantee clearance during
motion. Start each observation from the original pose to avoid accumulating
deformation.
"""
function relax_laminae!(index::MeshContactIndex; samples_per_section, fixed=Int[],
                         max_angle=pi/3, max_strain=0.25, max_displacement=Inf,
                         movement_weight=0, admissible=(i,mesh) -> true,
                         stiffness=nothing, previous=nothing)
    n = length(index)
    samples_per_section isa Union{Integer, AbstractVector{<:Integer}} ||
        throw(ArgumentError("Expected an integer or vector of integer section sizes"))
    widths = samples_per_section isa Integer ? fill(samples_per_section, n) : collect(samples_per_section)
    widths = Int.(widths)
    length(widths) == n || throw(DimensionMismatch("Expected a section size per mesh"))
    all(i -> i isa Integer && 1 <= i <= n, fixed) || throw(ArgumentError("Unknown fixed index"))
    limits = _motion_limits(index, widths, fixed, max_angle, max_strain,
                            max_displacement, movement_weight)
    _relax_laminae!(index, widths, fixed, limits, admissible, stiffness, previous)
end

function _relax_laminae!(index, widths, fixed, limits, admissible, stiffness, previous)
    n = length(index)
    initial = mesh_contacts(index)
    adj = [Int[] for _ in 1:n]
    for (i,j) in initial
        push!(adj[i], j)
        push!(adj[j], i)
    end
    isnothing(previous) || (!isnothing(stiffness) && previous isa AbstractVector &&
        length(previous) == n && firstindex(previous) == 1) ||
        throw(ArgumentError("Supply previous positions in index order with a stiffness function"))
    !isnothing(stiffness) && !applicable(stiffness, 1, 0.5) &&
        throw(ArgumentError("Expected stiffness(i, s)"))
    profiles = Dict{Int,NamedTuple}()
    areas = zeros(n)
    for i in 1:n
        (isempty(adj[i]) || i in fixed) && continue
        mesh = index[i]
        keys(GeometryBasics.vertex_attributes(mesh)) == (:position,) ||
            throw(ArgumentError("Use position-only blade meshes"))
        areas[i] = lamina_metrics(mesh; samples_per_section=widths[i]).area
        areas[i] > 0 || throw(ArgumentError("Expected positive blade area"))
        if !isnothing(stiffness)
            profiles[i] = _elastic_profile(mesh, widths[i], i, stiffness, previous)
        end
    end
    moved = Int[]
    seen = falses(n)
    for i in 1:n
        (seen[i] || isempty(adj[i])) && continue
        group = [i]
        seen[i] = true
        for j in group, k in adj[j]
            seen[k] && continue
            seen[k] = true
            push!(group, k)
        end
        all(j -> j in fixed || iszero(limits.angle[j]) || iszero(limits.cap[j]), group) && continue
        append!(moved, _bend_group!(index, group, adj, widths, areas, fixed, limits,
                                     admissible, profiles))
    end
    # Only original pairs can survive the acceptance checks.
    remaining = filter(initial) do (i, j)
        _bend_pair(index, i, index, j)
    end
    return (; initial, moved=sort!(moved), remaining)
end
