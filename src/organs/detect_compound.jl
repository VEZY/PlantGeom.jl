# The AMAP drawings attach at the origin and extend along +X. Look for an
# arrangement of separate surfaces, not a taxonomic diagnosis. All tolerances
# below are relative to the drawing radius or to a candidate blade's span.

# Weld coincident points only for the connectivity test. Two faces meeting at
# one vertex (the petiole tip, for example) can still belong to separate blades.
function _drawing_patches(points, faces)
    ids = Dict{SVector{3,Float64},Int}()
    weld = [get!(ids, p + _ZERO3, i) for (i,p) in enumerate(points)]
    roots = collect(1:length(faces))
    function root(i)
        while roots[i] != i
            roots[i] = roots[roots[i]]
            i = roots[i]
        end
        return i
    end
    edges = Dict{Tuple{Int,Int},Int}()
    for (i,f) in enumerate(faces)
        a, b, c = (weld[Int(j)] for j in f)
        for (u,v) in ((a,b), (b,c), (c,a))
            u == v && continue
            j = get!(edges, minmax(u,v), i)
            roots[root(i)] = root(j)
        end
    end
    patches = Dict{Int,Vector{Int}}()
    for (i,f) in enumerate(faces)
        append!(get!(Vector{Int}, patches, root(i)), (weld[Int(j)] for j in f))
    end
    return sort!([sort!(unique!(c)) for c in values(patches)]; by=first), weld
end

struct _BladePatch
    ids::Vector{Int}
    base::SVector{3,Float64}
    tip::SVector{3,Float64}
end

# Some drawings give a blade two independently triangulated halves. Require
# nearly identical ends and opposite sides of the chord before joining them.
function _join_blade!(blades, candidate, p, span)
    a, d = candidate.base, candidate.tip - candidate.base
    side(ids) = sum(i -> (p[i][1]-a[1])*d[2] - (p[i][2]-a[2])*d[1], ids)
    for blade in blades
        norm(blade.base - a) < 0.06 * span || continue
        norm(blade.tip - candidate.tip) < 0.06 * span || continue
        side(blade.ids) * side(candidate.ids) < 0 || return false
        union!(blade.ids, candidate.ids)
        return true
    end
    push!(blades, candidate)
    return true
end

# Estimate one mid-blade station from the two margins. If its centre falls
# well outside the chord, keep the simpler two-point guide instead.
function _blade_path(blade, hub, p)
    d = blade.tip - hub
    middle = sum(i -> p[i], blade.ids) / length(blade.ids)
    u = dot(middle - hub, d) / dot(d, d)
    if 0.2 < u < 0.8 && norm(middle - hub - u*d) < 0.14 * norm(d)
        return [hub, middle, blade.tip]
    end
    return [hub, blade.tip]
end

# Single fan, or paired blades on the two sides of a rachis with an optional
# terminal blade. Do not assign staggered or overlapping patches by guesswork.
function _blade_station(group, final, fan, hub, radius)
    if length(group) == 1
        b = only(group)
        return final && abs(b.tip[2]) < 0.10 * radius && b.tip[1] > hub[1] + 0.10 * radius
    end
    if !fan && length(group) > 2
        final && length(group) == 3 && any(b -> abs(b.tip[2]) < 0.08 * radius, group) || return false
    end
    ymin, ymax = extrema(b -> b.tip[2], group)
    ymin < -0.04 * radius && ymax > 0.04 * radius || return false
    zmin, zmax = extrema(b -> b.base[3], group)
    zmax - zmin <= 0.06 * radius || return false
    directions = SVector{3,Float64}[]
    for b in group
        d = b.tip - hub
        norm(b.base - hub) <= 0.27 * norm(d) || return false
        dir = d / norm(d)
        !fan && abs(dir[3]) > 0.8 && return false
        any(other -> dot(dir, other) > 0.98, directions) && return false
        push!(directions, dir)
    end
    return true
end

function _detect_compound(points, faces)
    length(points) >= 4 && length(faces) >= 6 || return nothing
    all(q -> length(q) == 3 && all(isfinite, q), points) || return nothing
    all(f -> length(f) == 3 && all(j -> 1 <= Int(j) <= length(points), f), faces) || return nothing
    p = _svec3.(points)
    radius = maximum(norm, p)
    isfinite(radius) && radius > 0 || return nothing
    patches, weld = _drawing_patches(p, faces)
    length(patches) >= 3 || return nothing
    counts = zeros(Int, length(p))
    for ids in patches
        counts[ids] .+= 1
    end
    blades = _BladePatch[]
    owners = zeros(Int, length(p))
    for ids in patches
        length(ids) >= 4 || return nothing
        # A shared hub has priority over proximity to the longitudinal axis.
        i = argmin(j -> abs(p[j][2]) + 0.15 * p[j][1], ids)
        a = p[i]
        tip = p[argmax(j -> norm(p[j] - a), ids)]
        if minimum(j -> norm(p[j]), ids) < 0.14 * radius &&
           maximum(j -> abs(p[j][2]), ids) < 0.035 * radius && tip[1] > 0.10 * radius
            owners[ids] .= 1
            continue
        end
        hub = argmax(j -> counts[j], ids)
        if counts[hub] >= 3
            a = p[hub]
            tip = p[argmax(j -> norm(p[j] - a), ids)]
        else
            far = p[argmax(j -> norm(p[j] - tip), ids)]
            if abs(far[2]) < 0.08 * radius && norm(far - a) < 0.32 * norm(tip - a)
                a = far
            end
        end
        span = norm(tip - a)
        a[1] >= -0.02 * radius && abs(a[2]) <= min(0.16 * radius, 0.30 * span) || return nothing
        span >= 0.095 * radius || return nothing
        _join_blade!(blades, _BladePatch(ids, a, tip), p, span) || return nothing
    end
    length(blades) >= 3 || return nothing
    sort!(blades; by=b -> (b.base[1], b.tip[2], b.tip[1]))
    carrier = [_ZERO3]
    paths = [carrier]
    start = 1
    while start <= length(blades)
        stop = start
        while stop < length(blades) && blades[stop+1].base[1] - blades[start].base[1] <= 0.025 * radius
            stop += 1
        end
        group = @view blades[start:stop]
        hub = sum(b -> b.base, group) / length(group)
        final = stop == length(blades)
        if hub[1] < 0.02 * radius
            final && return nothing  # no distinct carrier to bend
            hub = _ZERO3
        else
            push!(carrier, hub)
        end
        _blade_station(group, final, start == 1 && final, hub, radius) || return nothing
        for b in group
            push!(paths, _blade_path(b, hub, p))
            for j in b.ids
                if iszero(owners[j])
                    owners[j] = length(paths)
                else
                    # A welded base follows the carrier exactly once. Patches
                    # meeting elsewhere are likely parts of a continuous blade.
                    norm(p[j] - hub) <= 0.08 * radius || return nothing
                    owners[j] = 1
                end
            end
        end
        start = stop + 1
    end
    # Retain all original vertex indices, including unused SMB points.
    return (; paths, owners=[max(1, owners[j]) for j in weld])
end
