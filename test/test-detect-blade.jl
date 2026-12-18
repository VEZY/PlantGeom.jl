@testset "Trace a single blade from its triangle sections" begin
    detect = PlantGeom._detect_blade
    # Elevated margins, a depressed centre and a duplicated seam. The two
    # sides of the blade have no shared indices, only coincident coordinates.
    points = GeometryBasics.Point{3,Float64}[
        (0,0,0), (0.5,-0.2,0.12), (0.5,0,-0.05), (1,0,-0.2),
        (0,0,0), (0.5,0.2,0.12), (0.5,0,-0.05), (1,0,-0.2),
    ]
    faces = [GeometryBasics.TriangleFace(t...) for t in
             ((1,2,3), (2,4,3), (5,7,6), (7,8,6))]
    path = detect(points, faces)
    @test !isnothing(path)
    @test first(path) == (0,0,0)
    @test last(path) == (1,0,-0.2)
    @test all(p -> iszero(p[2]), path)
    @test all(>(0), diff(first.(path)))
    @test only(p[3] for p in path if p[1] == 0.5) ≈ -0.05
    @test all(isapprox.(last.(detect(2 .* points, reverse(faces))), 2 .* last.(path)))
    behind = copy(points)
    behind[1] = behind[5] = (-0.005,0,0)
    @test first(detect(behind, faces)) == (0,0,0)
    behind[1] = behind[5] = (-0.05,0,0)
    @test isnothing(detect(behind, faces))
    @test isnothing(detect(points[1:4], faces[1:2])) # half a blade
    @test isnothing(detect(points, [(1,2,3), (1,2,9)]))
    @test isnothing(detect(points, []))
    @test isnothing(detect([(0,0,0), (1,-0.2,0), (1,0.2,0), (1,0,0)],
                           [(1,2,4), (1,4,3)])) # blade base without a tip

    # Two distinct blades whose projections coincide have no unique profile.
    upper = [(x,y,z+0.1) for (x,y,z) in points]
    duplicate = [(a+8,b+8,c+8) for (a,b,c) in faces]
    @test isnothing(detect([Tuple.(points); upper], [Tuple.(faces); duplicate]))
    # A divided blade can still be connected at the insertion. The lateral
    # leaflets leave a gap even though a central leaflet covers the midline.
    divided = [(0,0,0), (0.5,-0.1,0), (0.5,0.1,0), (1,0,0),
               (0.5,-0.4,0), (0.8,-0.4,0), (0.5,0.4,0), (0.8,0.4,0)]
    @test isnothing(detect(divided, [(1,2,3), (2,4,3), (1,5,6), (1,8,7)]))
end

@testset "Separate stalks in AMAPSim drawings" begin
    for name in ("feucafe", "folpisum", "folpisum2")
        ref = reference_mesh(name)
        vertices = GeometryBasics.coordinates(ref.mesh)
        faces = GeometryBasics.faces(ref.mesh)
        guide = PlantGeom._detect_blade(vertices, faces)
        @test !isnothing(guide)
        @test last(guide)[1] == maximum(first, vertices)
        @test GeometryBasics.coordinates(reference_mesh(ref; skeleton=guide).mesh) == vertices
    end
    for name in ("debfcoco", "feujaca", "feaescu", "feuoliv")
        mesh = reference_mesh(name).mesh
        @test isnothing(PlantGeom._detect_blade(GeometryBasics.coordinates(mesh),
                                                GeometryBasics.faces(mesh)))
    end
    coffee = reference_mesh("feuicafe").mesh
    @test !isnothing(PlantGeom._detect_blade(GeometryBasics.coordinates(coffee),
                                            GeometryBasics.faces(coffee)))
end

@testset "A missing petiole needs a narrow centred blade base" begin
    for name in ("feucord01", "feucory01", "feui1041", "feuirub", "feuirub1")
        ref = reference_mesh(name)
        guide = PlantGeom._drawing_midrib(ref)
        @test guide[1] == (0,0,0)
        @test guide[2][1] == minimum(first, GeometryBasics.coordinates(ref.mesh))
    end
    f = [(1,2,3), (2,4,3)]
    p = [(0.32,0.,0.), (0.6,-0.25,0.), (0.6,0.25,0.), (1.,0.,0.)]
    @test !isnothing(PlantGeom._detect_blade(p,f))
    for base in ((0.32,0.05,0.), (0.45,0.,0.), (0.32,0.,0.15))
        p[1] = base
        @test isnothing(PlantGeom._detect_blade(p,f))
    end
end
