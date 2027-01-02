@testset "Mesh contacts with solid spheres" begin
    GB = PlantGeom.GeometryBasics
    ball = PlantGeom.ContactSphere
    hit = PlantGeom.has_mesh_contact
    penalty = PlantGeom.contact_penalty
    point(p) = GB.Point{3,Float64}(p...)
    face = GB.TriangleFace{Int}(1, 2, 3)
    triangle(a, b, c) = GB.Mesh([point(a), point(b), point(c)], [face])
    origin = (0, 0, 0)
    mesh = triangle(origin, (4, 0, 0), (0, 4, 0))
    probe = ball(point((1, 1, 0.5)), 1)
    @test probe.center isa GB.Vec{3,Float64}
    @test probe.radius === 1.0
    @test ball(probe.center, 1.0) === probe
    for radius in (-1, Inf, NaN)
        @test_throws ArgumentError ball(origin, radius)
    end
    @test_throws ArgumentError ball((0, NaN, 0), 1)
    @test_throws ArgumentError ball((0, 0), 1)

    function check_pair(surface, sphere, expected_hit, expected_penalty)
        index = PlantGeom.MeshContactIndex([surface])
        @test hit(surface, [sphere]) === expected_hit
        @test hit(index, sphere) === expected_hit
        @test penalty(surface, [sphere]) === expected_penalty
        @test penalty(sphere, index) === expected_penalty
    end

    # Face interior, tangent face and edge, zero radius, enclosed triangle.
    check_pair(mesh, probe, true, (1, 0.25))
    check_pair(mesh, ball((1, 1, 1), 1), true, (0, 0.0))
    check_pair(mesh, ball((2, -1, 0), 1), true, (0, 0.0))
    check_pair(mesh, ball((1, 1, 0), 0), true, (0, 0.0))
    check_pair(mesh, ball(origin, 5), true, (1, 25.0))
    check_pair(mesh, ball((3, 3, 0), 1), false, (0, 0.0)) # overlapping boxes
    check_pair(mesh, ball((1, 1, 2), 1), false, (0, 0.0))
    segment = triangle(origin, origin, (4, 0, 0))
    check_pair(segment, ball((2, 1, 0), 1), true, (0, 0.0))
    check_pair(segment, ball((2, 0.5, 0), 1), true, (1, 0.25))
    check_pair(triangle(origin, origin, origin), ball(origin, 1), true, (1, 1.0))

    # Use the deepest intrusion only, even when several faces touch.
    points = vcat(GB.coordinates(mesh), [point((0, 0, 0.25)), point((4, 0, 0.25)),
                                       point((0, 4, 0.25))])
    layers = GB.Mesh(GB.Point3f.(points), [GB.GLTriangleFace(1, 2, 3),
        GB.GLTriangleFace(4, 5, 6), GB.GLTriangleFace(1, 2, 3)])
    check_pair(layers, probe, true, (1, 0.5625))
    @test penalty(mesh, [probe, probe]) === (2, 0.5)
    index = PlantGeom.MeshContactIndex(GB.Mesh[mesh, layers])
    @test hit(index, probe)
    @test isnothing(index.cache[2]) # the first mesh was enough
    @test penalty(probe, index) === (2, 0.8125)
    empty_mesh = GB.Mesh(GB.coordinates(mesh), GB.TriangleFace{Int}[])
    index[2] = empty_mesh
    @test penalty(probe, index) === (1, 0.25)
    index[1] = empty_mesh
    @test !hit(index, probe)
    @test penalty(probe, index) === (0, 0.0)
    check_pair(empty_mesh, probe, false, (0, 0.0))
    @test !hit(mesh, PlantGeom.ContactSphere[])
    @test penalty(mesh, PlantGeom.ContactSphere[]) === (0, 0.0)
    @test !hit(PlantGeom.MeshContactIndex(GB.Mesh[]), probe)
end
