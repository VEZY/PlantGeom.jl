# The source mesh may be shared by several organs. Only the rendering copy
# receives smooth normals, texture coordinates and vertices at the UV seam.
function _botanical_mesh(mesh::GeometryBasics.AbstractMesh{3}, kind::Symbol; uv=nothing)
    kind in (:leaf, :bark) || _is_fruit_kind(kind) ||
        throw(ArgumentError("Unknown material kind $kind"))
    points = GeometryBasics.coordinates(mesh)
    faces = GeometryBasics.faces(mesh)
    isempty(faces) && throw(ArgumentError("A botanical mesh needs faces"))
    if !isnothing(uv)
        uv = _botanical_uv_input(uv, length(points), kind)
        # A normal FaceView may split vertices. Attach the custom UVs first
        # so each split copy retains the UV supplied for its original vertex.
        attributes = hasproperty(mesh, :normal) ? (; normal=mesh.normal) : (;)
        mesh = GeometryBasics.Mesh(points, faces; attributes..., uv)
    end
    source = GeometryBasics.expand_faceviews(mesh)
    positions = [GeometryBasics.Point3f(p) for p in source.position]
    all(p -> all(isfinite, p), positions) || throw(ArgumentError("Non-finite mesh positions"))
    triangles = collect(GeometryBasics.decompose(Face3, source.faces))
    normals = _botanical_normals(source, triangles)
    if hasproperty(source, :uv)
        coords = [GeometryBasics.Vec2f(t) for t in source.uv]
    else
        coords = _botanical_grid(length(positions), triangles, kind)
        if isnothing(coords)
            coords = _project_botanical_uv(source.position, normals, kind)
        end
        kind === :leaf || _split_uv_seam!(positions, triangles, normals, coords)
    end
    length(coords) == length(positions) || throw(ArgumentError("Expected one UV per vertex"))
    all(t -> all(isfinite, t), coords) || throw(ArgumentError("Non-finite texture coordinates"))
    return GeometryBasics.Mesh(positions, triangles; normal=normals, uv=coords)
end

function _botanical_uv_input(uv, n, kind)
    if uv isa Tuple{Integer,Integer}
        rows, cols = uv
        kind === :leaf && rows >= 2 && cols >= 2 && rows * cols == n ||
            throw(ArgumentError("Expected a leaf grid (rows, cols) matching $n vertices"))
        return _leaf_grid_uv(rows, cols)
    elseif uv isa AbstractVector{<:Real}
        length(uv) == 2n || throw(ArgumentError("Expected two UV components per vertex"))
        return [GeometryBasics.Vec2f(uv[i], uv[i+1]) for i in 1:2:2n]
    end
    uv isa AbstractVector && length(uv) == n && all(p -> length(p) == 2, uv) ||
        throw(ArgumentError("Expected one UV pair per vertex"))
    return GeometryBasics.Vec2f.(uv)
end

function _botanical_normals(mesh, triangles)
    points = mesh.position
    weights = fill(_ZERO3, length(points))
    for (a, b, c) in triangles
        p = _svec3(points[a])
        area = cross(_svec3(points[b]) - p, _svec3(points[c]) - p)
        weights[a] += area
        weights[b] += area
        weights[c] += area
    end
    if hasproperty(mesh, :normal)
        for i in 1:min(length(weights), length(mesh.normal))
            n = _svec3(mesh.normal[i])
            all(isfinite, n) && !iszero(n) && (weights[i] = n)
        end
    end
    # A pinched lamina may leave a corner incident only to collapsed
    # triangles. Borrow a neighbour's direction before splitting any seams.
    if any(iszero, weights)
        for face in triangles
            for i in face
                iszero(weights[i]) || continue
                weights[i] = sum(j -> weights[j], face)
            end
        end
    end
    return [GeometryBasics.Vec3f(iszero(w) ? _unit_axis(:z) : w / norm(w)) for w in weights]
end

function _leaf_grid_uv(rows, cols)
    return [GeometryBasics.Vec2f(i / (rows - 1), j / (cols - 1))
            for i in 0:rows-1 for j in 0:cols-1]
end

# Use connectivity rather than world coordinates so a blade may be posed,
# turned over or twisted without changing the layout of its veins.
function _botanical_grid(n, faces, kind)
    iseven(length(faces)) || return nothing
    cells = length(faces) ÷ 2
    if kind === :leaf
        # In a rectangular lamina, a triangle spans one row and one column.
        stride = maximum(first(faces)) - minimum(first(faces))
        for cols in (stride - 1, stride)
            cols >= 2 && n % cols == 0 || continue
            rows = n ÷ cols
            cells == (rows - 1) * (cols - 1) || continue
            all(f -> _adjacent_grid_face(f, cols), faces) || continue
            return _leaf_grid_uv(rows, cols)
        end
        # Built-in blades have one vertex at each tip instead of a whole row.
        rows = n - 2 - cells
        rows > 0 && (n - 2) % rows == 0 || return nothing
        cols = (n - 2) ÷ rows
        cols >= 2 || return nothing
        for f in faces
            if 1 in f
                maximum(f) <= cols + 1 || return nothing
            elseif n in f
                minimum(f) >= n - cols || return nothing
            else
                _adjacent_grid_face(f .- 1, cols) || return nothing
            end
        end
        uv = [GeometryBasics.Vec2f(i / (rows + 1), j / (cols - 1))
              for i in 1:rows for j in 0:cols-1]
        pushfirst!(uv, GeometryBasics.Vec2f(0, 0.5))
        push!(uv, GeometryBasics.Vec2f(1, 0.5))
        return uv
    end

    # Extrusions and lathes have closed rings and optionally two cap fans.
    capped = cells == n - 2
    sides = capped ? count(f -> n in f, faces) : n - cells
    count_ring_vertices = capped ? n - 2 : n
    sides >= 3 && count_ring_vertices % sides == 0 || return nothing
    rings = count_ring_vertices ÷ sides
    rings >= 2 || return nothing
    for f in faces
        if capped && n in f
            minimum(f) > n - 2 - sides || return nothing
        elseif capped && n - 1 in f
            all(i -> i == n - 1 || i <= sides, f) || return nothing
        else
            _adjacent_grid_face(f, sides; wrapped=true) || return nothing
        end
    end
    # Reserve half a row at each pole. Collapsing a cap onto one constant v
    # would make its UV derivative singular for normal mapping.
    padding = capped ? 0.5 : 0.0
    uv = [GeometryBasics.Vec2f(j / sides, (i + padding) / (rings - 1 + 2padding))
          for i in 0:rings-1 for j in 0:sides-1]
    capped && push!(uv, GeometryBasics.Vec2f(0.5, 0), GeometryBasics.Vec2f(0.5, 1))
    return uv
end

function _adjacent_grid_face(face, cols; wrapped=false)
    lo, hi = extrema(i -> (i - 1) ÷ cols, face)
    hi == lo + 1 || return false
    left, right = extrema(i -> (i - 1) % cols, face)
    return right == left + 1 || (wrapped && right - left == cols - 1)
end

# Irregular imported meshes have no intrinsic base or midrib. Give them a
# planar or radial projection along a long chord. Explicit UVs take priority.
function _project_botanical_uv(points, normals, kind)
    p = _svec3.(points)
    tip = argmax(q -> norm(q - first(p)), p)
    base = argmax(q -> norm(q - tip), p)
    axis = _normalize_or_fallback(tip - base, _unit_axis(:x))
    normal = _project_normal(sum(_svec3, normals), axis)
    side = cross(normal, axis)
    center = sum(p) / length(p)
    xlo, xhi = extrema(q -> dot(q, axis), p)
    ylo, yhi = extrema(q -> dot(q, side), p)
    fraction(x, lo, hi) = hi == lo ? 0.5 : (x - lo) / (hi - lo)
    return map(p) do q
        t = fraction(dot(q, axis), xlo, xhi)
        if kind === :leaf
            return GeometryBasics.Vec2f(t, fraction(dot(q, side), ylo, yhi))
        end
        r = q - center
        a, b = dot(r, side), dot(r, normal)
        u = 0.5 + atan(b, a) / (2π)
        v = _is_fruit_kind(kind) ? 0.5 + atan(dot(r, axis), hypot(a, b)) / π : t
        return GeometryBasics.Vec2f(u, v)
    end
end

function _split_uv_seam!(positions, faces, normals, uv)
    copies = Dict{Int,Int}()
    for (k, f) in enumerate(faces)
        lo, hi = extrema(i -> uv[i][1], f)
        hi - lo > 0.5 || continue
        faces[k] = Face3(map(f) do i
            uv[i][1] >= 0.5 && return i
            get!(copies, i) do
                push!(positions, positions[i])
                push!(normals, normals[i])
                push!(uv, uv[i] + GeometryBasics.Vec2f(1, 0))
                length(uv)
            end
        end)
    end
end
