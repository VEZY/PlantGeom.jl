function _blossom_mesh()
    points = GeometryBasics.Point3f[]
    faces = GeometryBasics.TriangleFace{Int}[]
    for k in 0:4, i in 0:12, j in -3:3
        t, w = i/12, j/3
        r = 0.045 + 0.55t - 0.052w^2*t
        a = 2pi*k/5 + w*0.56*(1.0-0.45t^6)
        push!(points, (0.18 + 0.34t^2 + 0.06w^2, r*cos(a), r*sin(a)))
        b = length(points)
        if i > 0 && j > -3
            push!(faces, (b-8,b-1,b), (b-8,b,b-7))
        end
    end
    disk = lathe_gen_mesh(16, [0,0.12,0.24,0.32], [0.01,0.11,0.14,0.01]; cap_ends=true)
    base = length(points)
    append!(points, GeometryBasics.coordinates(disk))
    for f in GeometryBasics.faces(disk)
        push!(faces, Tuple(f) .+ base)
    end
    return GeometryBasics.Mesh(points, faces)
end
