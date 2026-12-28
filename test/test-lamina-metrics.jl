module TestLaminaMetrics
using Test, PlantGeom
import GeometryBasics as GB

@testset "Material cuts on a single lamina" begin
    leaf = OrganMeshBuilder()
    add_lamina!(leaf, (0,0,0), 0.0, 0.0, 10.0, 4.0; steps=5, across=1,
                form=t -> 0.5 + 0.5t, drop=0, wave=0, camber=0)
    mesh = to_geometrybasics(leaf)
    function check(m, a, b)
        s = lamina_metrics(m; samples_per_section=3, interval=(a,b))
        @test s.area ≈ 20(b-a) + 10(b^2-a^2)
        @test s.midrib_length ≈ 10(b-a)
    end
    # Change diagonal and reverse winding on alternate cells.
    faces = copy(GB.faces(mesh))
    for j in 0:4
        i = 3j + 1
        faces[4j+1] = GB.TriangleFace{Int}(i, i+4, i+1)
        faces[4j+2] = GB.TriangleFace{Int}(i, i+3, i+4)
    end
    other = GB.Mesh(GB.coordinates(mesh), faces)
    for m in (mesh, other), ab in ((0.,1.), (.34,.34), (.21,.28), (.17,.79))
        check(m, ab...)
    end
    @test_throws ArgumentError lamina_metrics(mesh; samples_per_section=2)
    @test_throws ArgumentError lamina_metrics(mesh; samples_per_section=9)
    @test_throws ArgumentError lamina_metrics(mesh; samples_per_section=3, interval=(1,0))
    faces[1] = faces[2]
    bad = GB.Mesh(GB.coordinates(mesh), faces)
    @test_throws ArgumentError lamina_metrics(bad; samples_per_section=3)
    curved = OrganMeshBuilder()
    add_lamina!(curved, (2,1,-1), 0.2, 0.8, 12.0, 2.0; roll=0.65, drop=1.8)
    m = to_geometrybasics(curved)
    region(a, b) = lamina_metrics(m; samples_per_section=9, interval=(a,b))
    @test region(0,1).midrib_length ≈ 12
    @test region(0,1).area ≈ region(0,0.784).area + region(0.784,1).area
end
end
