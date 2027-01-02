using Colors: RGB
using GeometryBasics: Vec2d, Vec3d, Vec3f
using LinearAlgebra: cross, dot, normalize

# Read only the triangular, positive-index subset used by the two ambientCG
# models. Each corner has its own UV index, including on atlas seams.
function _fruit_obj(path, preset)
    points = Vec3d[]
    texcoords = Vec2d[]
    faces = NTuple{3,Tuple{Int,Int}}[]
    for line in eachline(path)
        if startswith(line, "v ")
            push!(points, Vec3d(parse.(Float64, split(line)[2:4])...))
        elseif startswith(line, "vt ")
            push!(texcoords, Vec2d(parse.(Float64, split(line)[2:3])...))
        elseif startswith(line, "f ")
            face = split(line)
            length(face) == 4 || error("Expected triangles in $path")
            corners = ntuple(3) do i
                indices = split(face[i + 1], '/')
                (parse(Int, indices[1]), parse(Int, indices[2]))
            end
            push!(faces, corners)
        end
    end

    # Both scans enclose their bounding-box centre. Orient the stem end up.
    # The apple's two dimples lie along a slightly tilted OBJ Y axis.
    lo = reduce((a, b) -> min.(a, b), points)
    hi = reduce((a, b) -> max.(a, b), points)
    centre = (lo + hi) / 2
    z = preset === :apple ? normalize(Vec3d(0.02, 1, 0.17)) : Vec3d(0, 0, 1)
    y = normalize(cross(z, Vec3d(1, 0, 0)))
    x = cross(y, z)
    for i in eachindex(points)
        p = points[i] - centre
        points[i] = Vec3d(dot(p, x), dot(p, y), dot(p, z))
    end
    return points, texcoords, faces
end

# A spherical cap enclosing the triangle bounds the possible ray directions.
# Leave columns unwrapped for triangles that straddle the longitude seam.
function _fruit_window(a, b, c, w, h)
    centre = normalize(a + b + c)
    radius = acos(clamp(minimum(p -> dot(centre, normalize(p)), (a, b, c)), -1, 1))
    lat = asin(clamp(centre[3], -1, 1))
    lon = atan(centre[2], centre[1])
    col = 0.5 + w * (0.5 + lon / (2π))
    row = 0.5 + h * (0.5 + lat / π)
    dy = h * radius / π
    rows = max(1, floor(Int, row - dy)):min(h, ceil(Int, row + dy))
    abs(lat) + radius >= π / 2 && return 1:w, rows
    dx = w / (2π) * asin(min(1, sin(radius) / cos(lat)))
    return floor(Int, col - dx):ceil(Int, col + dx), rows
end

_fruit_pixel(c::RGB) = Vec3f(c.r, c.g, c.b)
_fruit_pixel(c) = Float32(c)

# OBJ vt increases upwards. PNG rows start at the top of the atlas.
@inline function _fruit_sample(image, uv)
    h, w = size(image)
    x = clamp(0.5 + uv[1] * w, 1, w)
    y = clamp(0.5 + (1 - uv[2]) * h, 1, h)
    i, j = floor(Int, x), floor(Int, y)
    i2, j2 = min(i + 1, w), min(j + 1, h)
    s, t = Float32(x - i), Float32(y - j)
    a = (1 - s) * _fruit_pixel(image[j, i]) + s * _fruit_pixel(image[j, i2])
    b = (1 - s) * _fruit_pixel(image[j2, i]) + s * _fruit_pixel(image[j2, i2])
    return (1 - t) * a + t * b
end

# Express the same tangent perturbation in the new UV frame. The tangent
# follows increasing longitude on the triangle. OpenGL +Y points up the
# image, towards *decreasing* latitude in the new south-to-north map.
@inline function _fruit_normal(value, n, tangent, bitangent, east, ray)
    x, y, z = 2 .* value .- 1
    bump = x * tangent + y * bitangent
    t = normalize(dot(n, ray) * east - dot(n, east) * ray)
    v = normalize(Vec3d(dot(bump, t), -dot(bump, cross(n, t)), max(z, 1e-6)))
    return RGB{Float32}((0.5 .+ 0.5 .* v)...)
end

"""
    _project_fruit(preset, obj_path, albedo, normal, roughness; width=1024)

Transfer the ambientCG apple or mango atlas to an equirectangular image.
Only the textures are projected. The original plant mesh remains unchanged.
"""
function _project_fruit(preset, obj_path, albedo, normal, roughness; width::Integer=1024)
    preset in (:apple, :mango) || throw(ArgumentError("Expected :apple or :mango"))
    width >= 2 || throw(ArgumentError("Expected at least two columns"))
    w, h = Int(width), Int(width) ÷ 2
    points, uv, faces = _fruit_obj(obj_path, preset)
    longitudes = [sincospi(2 * (x - 0.5) / w - 1) for x in 1:w]
    latitudes = [sincospi((y - 0.5) / h - 0.5) for y in 1:h]
    depth = zeros(h, w)
    colors = Matrix{RGB{Float32}}(undef, h, w)
    normals = similar(colors)
    rough = Matrix{Float32}(undef, h, w)
    for face in faces
        a, b, c = map(index -> points[index[1]], face)
        ta, tb, tc = map(index -> uv[index[2]], face)
        e, f = b - a, c - a
        n = cross(e, f)
        volume = dot(n, a)
        volume > 0 || continue  # outward-facing intersections only
        n = normalize(n)
        s, t = tb - ta, tc - ta
        handedness = sign(s[1] * t[2] - s[2] * t[1])
        iszero(handedness) && error("Degenerate UV triangle in $obj_path")
        tangent = handedness * normalize(t[2] * e - s[2] * f)
        bitangent = handedness * cross(n, tangent)

        # Cramer's rule gives barycentric weights up to a common scale.
        # Keep the outermost skin where the ray crosses a dimple twice.
        na, nb, nc = cross(b, c), cross(c, a), cross(a, b)
        columns, rows = _fruit_window(a, b, c, w, h)
        for column in columns
            x = mod1(column, w)
            slon, clon = longitudes[x]
            east = Vec3d(-slon, clon, 0)
            for y in rows
                slat, clat = latitudes[y]
                ray = Vec3d(clat * clon, clat * slon, slat)
                i, j, k = dot(ray, na), dot(ray, nb), dot(ray, nc)
                min(i, j, k) >= -1e-15 || continue
                scale = i + j + k
                distance = volume / scale
                distance > depth[y, x] || continue
                depth[y, x] = distance
                coord = (i * ta + j * tb + k * tc) / scale
                colors[y, x] = RGB{Float32}(clamp.(_fruit_sample(albedo, coord), 0f0, 1f0)...)
                normals[y, x] = _fruit_normal(_fruit_sample(normal, coord), n,
                    tangent, bitangent, east, ray)
                rough[y, x] = clamp(_fruit_sample(roughness, coord), 0f0, 1f0)
            end
        end
    end
    any(iszero, depth) && error("Incomplete radial coverage in $obj_path")
    return (; albedo=colors, normal=normals, roughness=rough)
end
