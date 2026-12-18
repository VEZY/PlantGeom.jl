# Estimate a longitudinal profile only for drawings already identified as
# leaf blades or individual leaflets. These are geometric screening rules,
# not an inference of species, mechanical state or actual vascular anatomy.

# SMB can duplicate vertices at polygon seams, or store the stalk and blade
# as separate parts. Weld exactly coincident coordinates for this check only.
# All vertices away from the narrow stalk corridor must belong to one part.
function _one_blade_component(points, faces, halfwidth)
    representatives = Dict{NTuple{3,Float64},Int}()
    ids = [get!(representatives, Tuple(p), i) for (i,p) in enumerate(points)]
    neighbors = [Int[] for _ in points]
    for face in faces
        length(face) == 3 && all(i -> 1 <= Int(i) <= length(points), face) || return false
        a, b, c = (ids[Int(i)] for i in face)
        for (u,v) in ((a,b), (b,c), (c,a))
            push!(neighbors[u], v)
            push!(neighbors[v], u)
        end
    end
    broad = [ids[i] for i in eachindex(points) if abs(points[i][2]) > 0.15 * halfwidth]
    visited = falses(length(points))
    stack = [first(broad)]
    while !isempty(stack)
        i = pop!(stack)
        visited[i] && continue
        visited[i] = true
        append!(stack, neighbors[i])
    end
    return all(i -> visited[i], broad)
end

# Intersect the actual triangles with a plane of constant X. An interval is
# the extent of one cut in Y. At Y=0, use the height of the cut itself,
# rather than averaging the two margins of a folded or cupped blade.
function _blade_slice(points, faces, x, intervals)
    empty!(intervals)
    zmin, zmax = Inf, -Inf
    low, high = Inf, -Inf
    for face in faces
        a = points[Int(face[3])]
        first_hit = true
        y1 = z1 = 0.0
        for index in face
            b = points[Int(index)]
            # Half-open intervals count a vertex on the plane only once.
            if (a[1] > x) != (b[1] > x)
                t = (x - a[1]) / (b[1] - a[1])
                y = a[2] + t * (b[2] - a[2])
                z = a[3] + t * (b[3] - a[3])
                low, high = min(low, z), max(high, z)
                if first_hit
                    y1, z1 = y, z
                    first_hit = false
                else
                    lo, hi = minmax(y, y1)
                    push!(intervals, (lo, hi))
                    if lo <= 0 <= hi
                        if lo == hi
                            zmin, zmax = min(zmin, z1, z), max(zmax, z1, z)
                        else
                            center = z1 - y1 * (z - z1) / (y - y1)
                            zmin, zmax = min(zmin, center), max(zmax, center)
                        end
                    end
                end
            end
            a = b
        end
    end
    isempty(intervals) && return nothing
    sort!(intervals)
    left, right = first(intervals)
    gap = 0.0
    for (lo, hi) in intervals
        gap = max(gap, lo - right)
        right = max(right, hi)
    end
    # A thin, slightly offset petiole may miss the centre plane.
    centered = isfinite(zmin)
    z = centered ? (zmin + zmax) / 2 : (low + high) / 2
    depth = centered ? zmax - zmin : high - low
    return (; left, right, gap, centered, z, depth)
end

function _detect_blade(points, faces)
    length(points) >= 4 && length(faces) >= 2 || return nothing
    all(p -> length(p) == 3 && all(isfinite, p), points) || return nothing
    xmin, xmax = extrema(first, points)
    ymin, ymax = extrema(p -> p[2], points)
    halfwidth = max(-ymin, ymax)
    # The current guide convention requires +X away from an insertion at
    # the origin, with meaningful width on both sides of Y=0.
    xmax > 0 && -0.01 * xmax <= xmin <= 0.40 * xmax || return nothing
    halfwidth > 0 && min(-ymin, ymax) >= 0.55 * halfwidth || return nothing
    # A short petiole can have a few vertices just behind the attachment.
    # Keep the original origin and reject any overhang of the blade itself.
    all(p -> p[1] >= 0 || (abs(p[2]) <= 0.15 * halfwidth && abs(p[3]) <= 0.03 * xmax),
        points) || return nothing
    base = filter(p -> p[1] <= xmin + 0.02 * xmax, points)
    tip = filter(p -> p[1] >= 0.98 * xmax, points)
    minimum(p -> hypot(p[2], p[3]), base) <= 0.08 * xmax || return nothing
    # Some drawings omit the petiole entirely. Only bridge a long gap
    # when the blade starts on a narrow, centred attachment.
    gap = xmin > 0.15 * xmax
    if gap
        maximum(p -> abs(p[2]), base) <= 0.08 * halfwidth || return nothing
        maximum(p -> abs(p[3]), base) <= 0.08 * xmax || return nothing
    end
    maximum(p -> abs(p[2]), base) <= 0.45 * halfwidth || return nothing
    maximum(p -> abs(p[2]), tip) <= 0.30 * halfwidth || return nothing
    _one_blade_component(points, faces, halfwidth) || return nothing

    # Uniform spacing avoids bias towards heavily tessellated parts. Require
    # a single broad zone with continuous bilateral support in its interior.
    n = 20
    path = [(0.0, 0.0, 0.0)]
    broad = Int[]
    notches = Int[]
    intervals = Tuple{Float64,Float64}[]
    start = max(0.0, xmin)
    if gap
        zlo, zhi = extrema(p[3] for p in base if p[1] == xmin)
        zhi - zlo <= 0.05 * xmax || return nothing
        push!(path, (xmin, 0.0, (zlo + zhi) / 2))
    end
    for i in 1:n-1
        x = start + (i / n) * (xmax - start)
        cut = _blade_slice(points, faces, x, intervals)
        isnothing(cut) && return nothing
        abs(cut.left + cut.right) <= 0.40 * halfwidth || return nothing
        cut.depth <= 0.05 * xmax || return nothing
        if cut.right - cut.left > 0.30 * halfwidth
            cut.centered || return nothing
            push!(broad, i)
        end
        cut.gap > 0.08 * halfwidth && push!(notches, i)
        push!(path, (x, 0.0, cut.z))
    end
    length(broad) >= n ÷ 3 && last(broad)-first(broad)+1 == length(broad) || return nothing
    # A cordate base or a lobed tip can cut across several margins. Multiple
    # ribbons through the body of the blade suggest separate leaflets.
    all(i -> i == first(broad) || last(broad)-1 <= i <= last(broad), notches) ||
        return nothing
    zlo, zhi = extrema(p[3] for p in tip if p[1] == xmax)
    zhi - zlo <= 0.05 * xmax || return nothing
    push!(path, (xmax, 0.0, (zlo + zhi) / 2))
    for i in 2:length(path)
        a, b = path[i-1], path[i]
        abs(b[3] - a[3]) <= 3 * (b[1] - a[1]) || return nothing
    end
    return path
end
