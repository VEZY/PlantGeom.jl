using Test
using LinearAlgebra: norm
import GeometryBasics
import PlantGeom

@testset "Botanical mesh coordinates" begin
    GB = GeometryBasics
    prepare = PlantGeom._botanical_mesh
    @testset "Blade grids, collapsed ends and authored winding" begin
        leaf = PlantGeom.lamina_mesh(0.35, 0.12; n_long=8, n_half=3)
        p = prepare(leaf, :leaf)
        @test p.position == GB.Point3f.(leaf.position)
        @test p.faces == leaf.faces
        @test p.faces !== leaf.faces
        @test all(==(GB.Vec3f(0, 0, 1)), p.normal)
        @test p.uv == [GB.Vec2f(i / 8, j / 6) for i in 0:8 for j in 0:6]
        @test p.uv == prepare(leaf, :leaf; uv=(9, 7)).uv
        @test !hasproperty(leaf, :uv)
        @test_throws ArgumentError prepare(leaf, :leaf; uv=(8, 7))
        mirrored = GB.Mesh(leaf.position, [PlantGeom.face3(a, c, b) for (a, b, c) in leaf.faces])
        @test all(==(GB.Vec3f(0, 0, -1)), prepare(mirrored, :leaf).normal)
        other_diagonal = GB.Mesh(leaf.position, [isodd(k) ?
            PlantGeom.face3(a, a+7, a+1) : PlantGeom.face3(a+1, a+7, a+8)
            for (k, (a, _, _)) in enumerate(leaf.faces)])
        @test prepare(other_diagonal, :leaf).uv == p.uv
        for name in (:cereal, :lobed, :broadleaf)
            curved = PlantGeom.reference_mesh(name; bend=110, twist=85).mesh
            blade = prepare(curved, :leaf)
            @test blade.uv == prepare(PlantGeom.reference_mesh(name).mesh, :leaf).uv
            @test first(blade.uv) == GB.Vec2f(0, 0.5)
            @test last(blade.uv) == GB.Vec2f(1, 0.5)
            @test all(uv -> uv[2] == 0.5, blade.uv[3:3:end-1])
            @test all(n -> norm(n) ≈ 1f0, blade.normal)
        end
    end

    @testset "Explicit attributes and fallback projection" begin
        pts = [GB.Point3f(0, 0, 0), GB.Point3f(0, 1, 0), GB.Point3f(0, 1, 2)]
        faces = [GB.GLTriangleFace(1, 2, 3)]
        uv = [GB.Vec2f(0, 0.5), GB.Vec2f(0.3, 0), GB.Vec2f(1, 1)]
        normal = fill(GB.Vec3f(-1, 0, 0), 3)
        tri = GB.Mesh(pts, faces; uv, normal)
        @test prepare(tri, :leaf).uv == uv
        @test prepare(tri, :leaf).normal == normal
        @test prepare(tri, :leaf; uv=Tuple.(reverse(uv))).uv == reverse(uv)
        @test prepare(tri, :leaf; uv=[0, 0, 0.5, 1, 1, 0]).uv[2] == GB.Vec2f(0.5, 1)
        @test_throws ArgumentError prepare(tri, :leaf; uv=uv[1:2])
        @test_throws ArgumentError prepare(tri, :leaf; uv=[0, NaN, 0, 0, 0, 0])
        for kind in (:leaf, :cherry, :bark)
            surface = prepare(GB.Mesh(pts, faces), kind)
            @test all(isfinite, surface.uv)
            @test all(==(GB.Vec3f(1, 0, 0)), surface.normal)
            @test [surface.position[i] for i in only(surface.faces)] == pts
        end
    end

    @testset "Tube and fruit seams preserve every oriented triangle" begin
        branch = PlantGeom.extrude_tube_mesh([(1, 1, 0), (0, 1, 1), (2, 3, 4)]; n_sides=7)
        for (mesh, kind) in ((branch, :bark), (PlantGeom.reference_mesh(:berry).mesh, :cherry))
            before = copy(mesh.faces)
            part = prepare(mesh, kind)
            @test length(part.position) > length(mesh.position)
            @test length(part.faces) == length(before)
            @test mesh.faces == before
            @test all(n -> norm(n) ≈ 1f0, part.normal)
            @test all(zip(before, part.faces)) do (a, b)
                all(i -> GB.Point3f(mesh.position[a[i]]) == part.position[b[i]], 1:3)
            end
            @test all(part.faces) do face
                lo, hi = extrema(i -> part.uv[i][1], face)
                hi - lo <= 0.5
            end
            @test all(i -> 0 <= i[1] <= 1 && 0 <= i[2] <= 1, part.uv)
            seam = findfirst(==(first(part.uv) + GB.Vec2f(1, 0)), part.uv)
            @test first(part.normal) == part.normal[seam]
            @test all(part.faces) do (a, b, c)
                u, v = part.uv[b] - part.uv[a]
                s, t = part.uv[c] - part.uv[a]
                !iszero(u * t - s * v)
            end
        end
    end
end
