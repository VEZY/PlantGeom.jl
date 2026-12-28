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
