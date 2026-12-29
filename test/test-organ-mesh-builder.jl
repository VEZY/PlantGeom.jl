module TestOrganMeshBuilder
using Test, PlantGeom, LinearAlgebra
import GeometryBasics as GB

function triangle(mesh, face)
    p = GB.coordinates(mesh)
    return p[face[1]], p[face[2]], p[face[3]]
end

@testset "Open tubes, changing frames and independent surfaces" begin
    b = OrganMeshBuilder()
    a, d = (0, 0, 0), (0, 0, 2)
    @test add_tube!(b, a, d, 1, 0.5; sides=8) === b
    tube = to_geometrybasics(b)
    @test length(GB.coordinates(tube)) == 16
    @test length(GB.faces(tube)) == 16
    @test all(p -> hypot(p[1], p[2]) ≈ 1 - p[3] / 4, GB.coordinates(tube))
    @test all(GB.faces(tube)) do f
        p, q, r = triangle(tube, f)
        dot(cross(q - p, r - p), GB.Vec3d(p[1], p[2], 0)) > 0
    end
    # Change from vertical to horizontal through a corner in the path.
    pts = [(1, 0, 0), (1, 0, 1), (2, 0, 1), (3, 0, 1)]
    @test add_tube!(b, pts, 0.15; sides=5) === b
    @test length(b.points) == 36 && length(b.faces) == 46
    @test all(f -> minimum(f) > 16, b.faces[17:end])
    @test all(p -> all(isfinite, p), b.points)
    # Mesh snapshots never follow subsequent edits of the builder.
    @test length(GB.coordinates(tube)) == 16
    @test length(GB.faces(tube)) == 16
    @test add_tube!(b, a, a, 1.0, 1.0) === b
    @test length(b.faces) == 46
end

@testset "Ellipsoid poles and orientation" begin
    b = OrganMeshBuilder()
    origin = GB.Vec3d(3, 4, 5)
    add_tube!(b, (0, 0, 0), (1, 0, 0), 0.01, 0.01; sides=3)
    @test add_ellipsoid!(b, origin, [2, 0, 0], 6, 2; sides=8, rings=4) === b
    mesh = to_geometrybasics(b)
    points = GB.coordinates(mesh)[7:end]
    faces = GB.faces(mesh)[7:end]
    @test length(points) == 26
    @test length(faces) == 48
    @test maximum(first, points) == 6 && minimum(first, points) == 0
    @test all(p -> ((p[1]-3)/3)^2 + ((p[2]-4)/2)^2 + ((p[3]-5)/2)^2 ≈ 1, points)
    @test all(f -> minimum(f) > 6, faces)
    @test all(faces) do f
        p, q, r = triangle(mesh, f)
        dot(cross(q - p, r - p), GB.Vec3d(p) - origin) > 0
    end
    directed = Set((f[i], f[mod1(i + 1, 3)]) for f in faces for i in 1:3)
    @test length(directed) == 3length(faces)
    @test all(((i, j),) -> (j, i) in directed, directed)
end

@testset "Lamina shape, measured widths and attachment of the midrib" begin
    a = (0, 0, 0)
    for form in (:oval, :grass, :point, :elliptic, t -> 1 - t^2)
        b = OrganMeshBuilder()
        rib = add_lamina!(b, a, 0, 0, 12, 4; form, drop=0, wave=0, camber=0, steps=6, across=2)
        @test length(b.points) == 35 && length(b.faces) == 48
        @test b.points[3:5:end] == rib
        @test first(rib) == GB.Vec3d(0, 0, 0) && last(rib) == GB.Vec3d(12, 0, 0)
        @test extrema(p -> p[2], b.points) == (-2.0, 2.0)
        @test all(p -> p[3] == 0, b.points)
        mesh = to_geometrybasics(b)
        @test all(GB.faces(mesh)) do f
            p, q, r = triangle(mesh, f)
            cross(q - p, r - p)[3] > 0
        end
    end
    b = OrganMeshBuilder()
    rib = add_lamina!(b, a, 0.25, 0.53, 12, 4; drop=1.7, roll=-0.3, sweep=0.2)
    @test sum(norm, diff(rib)) ≈ 12
    @test norm(last(rib) - first(rib)) < 12
    @test maximum(last, rib) > last(last(rib))
    add_tube!(b, rib, range(0.06, 0.01; length=length(rib)); sides=5)
    ref = RefMesh("leaf", to_geometrybasics(b))
    @test length(GB.coordinates(ref.mesh)) == length(rib) * (9 + 5)
    @test all(isfinite, Iterators.flatten(ref.normals))
end

@testset "One-sided lamina area and unchanged nominal width" begin
    base = (1, 2, 3)
    for (steps, across) in ((6, 1), (18, 4)), scale in (0.01, 1.0),
        form in (:oval, :point, :elliptic, :grass, t -> 1 - t^2)
        b = OrganMeshBuilder()
        add_tube!(b, (0, 0, 0), base, 0.1, 0.05)
        points, faces = copy(b.points), copy(b.faces)
        len, width = 12scale, 4scale
        args = (base, 0.3, -0.5, len, width)
        kwargs = (; form, steps, across, drop=0.8, sweep=0.2, roll=-0.3, wave=0.0)
        rib = add_lamina!(OrganMeshBuilder(), args...; kwargs...)
        target = 0.66 * len * width
        @test add_lamina!(b, args...; kwargs..., target_area=target) == rib
        @test b.points[1:length(points)] == points
        @test b.faces[1:length(faces)] == faces
        chord = 2across + 1
        added = b.points[length(points)+1:end]
        @test added[across+1:chord:end] == rib
        @test maximum(norm, added[1:chord:end] - added[chord:chord:end]) ≈ width
        mesh = to_geometrybasics(b)
        area = sum(GB.faces(mesh)[length(faces)+1:end]) do face
            a, p, q = triangle(mesh, face)
            norm(cross(p - a, q - a)) / 2
        end
        @test area ≈ target rtol=1e-8
    end
end

@testset "Target area limits and rollback" begin
    b = OrganMeshBuilder()
    a = (0, 0, 0)
    add_lamina!(b, a, 0, 0, 12, 4; wave=0.06, phase=1.2, target_area=32)
    mesh = to_geometrybasics(b)
    area = sum(GB.faces(mesh)) do face
        x, y, z = triangle(mesh, face)
        norm(cross(y - x, z - x)) / 2
    end
    @test area ≈ 32 rtol=1e-8
    for target_area in (0, -1, NaN, Inf, true, :invalid, 0.1, 96.0)
        @test_throws ArgumentError add_lamina!(b, a, 0, 0, 12, 4; target_area)
        @test b.points == GB.coordinates(mesh)
        @test b.faces == GB.faces(mesh)
    end
    # A rectangular strip has no adjustable widths.
    kwargs = (; form=t -> 1, drop=0, wave=0, camber=0)
    @test_throws ArgumentError add_lamina!(b, a, 0, 0, 12, 4; kwargs..., target_area=32)
    @test b.points == GB.coordinates(mesh)
    @test b.faces == GB.faces(mesh)
    plain = OrganMeshBuilder()
    fitted = OrganMeshBuilder()
    add_lamina!(plain, a, 0, 0, 12, 4; kwargs..., target_area=nothing)
    add_lamina!(fitted, a, 0, 0, 12, 4; kwargs..., target_area=48)
    @test plain.points == fitted.points && plain.faces == fitted.faces

    # Flat profile [f, 0.5, 1, 0.5, f]. Both limiting profiles are attainable.
    for q in (-1, 1)
        edge = OrganMeshBuilder()
        f = 0.005
        w = 0.5 + q * (0.5 - f) * 0.5 / (1 - f)
        target_area = 48 * (1 + 2w + f) / 4
        add_lamina!(edge, a, 0, 0, 12, 4; form=t -> 1 - abs(2t - 1), steps=4,
                    across=1, drop=0, wave=0, camber=0, target_area)
        widths = norm.(edge.points[1:3:end] - edge.points[3:3:end])
        @test widths ≈ 4 .* [f, w, 1, w, f]
    end
end

@testset "Bad input cannot partially append an organ" begin
    b = OrganMeshBuilder()
    a, d = (0, 0, 0), (0, 0, 2)
    @test_throws ArgumentError add_tube!(b, [a], [1])
    @test_throws DimensionMismatch add_tube!(b, [a, d], [1])
    @test_throws ArgumentError add_tube!(b, [a, d], [1, -2])
    @test_throws ArgumentError add_tube!(b, [a, d, d], 1)
    @test_throws ArgumentError add_tube!(b, [a, d, a], 1)
    @test_throws ArgumentError add_tube!(b, [a, d], 1; sides=1)
    @test_throws ArgumentError add_tube!(b, [a, d, (1, 1, NaN)], 1)
    @test_throws DimensionMismatch add_ellipsoid!(b, a, (1, 2), 5, 2)
    @test_throws ArgumentError add_ellipsoid!(b, a, a, 5, 2)
    @test_throws ArgumentError add_ellipsoid!(b, a, d, 5, 2; rings=1)
    @test_throws ArgumentError add_lamina!(b, a, 0, 0, -1, 1)
    @test_throws ArgumentError add_lamina!(b, a, 0, 0, 1, 1; steps=1)
    @test_throws ArgumentError add_lamina!(b, a, 0, 0, 1, 1; wave=Inf)
    @test_throws ArgumentError add_lamina!(b, a, 0, 0, 1, 1; form=t -> 0)
    @test_throws ArgumentError add_lamina!(b, a, 0, 0, 1, 1; form=t -> 0.5 - t)
    @test_throws ArgumentError add_lamina!(b, a, 0, 0, 1, 1; form=:invalid)
    @test isempty(b.points) && isempty(b.faces)
end
end
