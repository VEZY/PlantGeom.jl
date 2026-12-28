"""
    lamina_metrics(mesh; samples_per_section, interval=(0.0, 1.0))

Measure `midrib_length` and one-sided `area` of a triangulated blade strip
in mesh units and squared mesh units. Supply just the blade, without a tube,
petiole, or extra surface. Sections are stored from base to tip, each with
an odd number of points ordered from one edge through the midrib to the other.
For [`add_lamina!`](@ref), use `samples_per_section = 2 * across + 1`.

`interval` limits the measurement to material coordinates along the blade.
Section indices are equally spaced in this coordinate. These are fractions
of arc length only for equally spaced midrib samples. Each boundary clips
triangles continuously, including on folded or twisted surfaces.

```jldoctest
julia> leaf = OrganMeshBuilder();

julia> add_lamina!(leaf, (0,0,0), 0.0, 0.0, 12.0, 2.0; steps=6, across=2);

julia> m = lamina_metrics(to_geometrybasics(leaf); samples_per_section=5, interval=(0.5, 1.0));

julia> m.midrib_length ≈ 6 && m.area > 0
true
```
"""
function lamina_metrics(mesh; samples_per_section::Integer, interval=(0.0, 1.0))
    n = samples_per_section
    points = GeometryBasics.coordinates(mesh)
    faces = GeometryBasics.faces(mesh)
    n >= 3 && isodd(n) && length(points) % n == 0 ||
        throw(ArgumentError("Expected odd, complete sections with a central midrib"))
    steps = length(points) ÷ n - 1
    steps > 0 && length(faces) == 2 * steps * (n - 1) ||
        throw(ArgumentError("Expected a single, complete blade strip"))
    length(interval) == 2 && 0 <= interval[1] <= interval[2] <= 1 ||
        throw(ArgumentError("Expected an ordered interval within [0,1]"))
    lo, hi = Float64.(interval) .* steps
    center = (n + 1) ÷ 2
    arc = 0.0
    for j in 0:(steps - 1)
        k = center + j * n
        segment = _OrganVector(points[k + n]) - _OrganVector(points[k])
        arc += norm(segment) * (clamp(hi - j, 0, 1) - clamp(lo - j, 0, 1))
    end
    # In each cell, each triangle omits one corner. A complete pair
    # omits opposite corners (0,3) or (1,2), irrespective of winding.
    cells = zeros(UInt8, steps * (n - 1))
    area = 0.0
    for face in faces
        length(face) == 3 || throw(ArgumentError("Expected triangular faces"))
        ids = ntuple(i -> Int(face[i]) - 1, 3)
        rows = map(i -> div(i, n), ids)
        cols = map(i -> rem(i, n), ids)
        j, j1 = extrema(rows)
        k, k1 = extrema(cols)
        0 <= j < steps && 0 <= k < n - 1 && j1 == j + 1 && k1 == k + 1 &&
            ids[1] != ids[2] && ids[1] != ids[3] && ids[2] != ids[3] ||
            throw(ArgumentError("A face must span one cell of the blade strip"))
        upper = sum(rows) - 3j
        omitted = 6 - (2 * upper + sum(cols) - 3k)
        idx = 1 + j * (n - 1) + k
        cells[idx] |= 0x01 << omitted
        # A triangle with one basal vertex grows quadratically with the
        # cut position. For two basal vertices use the opposite cap.
        a = clamp(lo - j, 0, 1)
        b = clamp(hi - j, 0, 1)
        weight = (b - a) * (upper == 2 ? a + b : 2 - a - b)
        p, q, r = map(i -> _OrganVector(points[i + 1]), ids)
        area += weight * norm(cross(q - p, r - p)) / 2
    end
    all(mask -> mask == 0x09 || mask == 0x06, cells) ||
        throw(ArgumentError("Expected two complementary triangles per cell"))
    isfinite(arc) && isfinite(area) || throw(ArgumentError("Non-finite blade geometry"))
    return (midrib_length=arc, area=area)
end
