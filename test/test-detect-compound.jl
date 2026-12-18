@testset "Guide estimates from separate AMAP blade surfaces" begin
    function drawing(name)
        mesh = reference_mesh(name).mesh
        return GeometryBasics.coordinates(mesh), GeometryBasics.faces(mesh)
    end

    for (name, nblades) in (("feujaca", 24), ("feujaca1", 24), ("feaescu", 7),
                            ("sylfeuimar", 7), ("feuimar", 5), ("feufrax3", 9),
                            ("feumao2", 5), ("feumao21", 5), ("feutrif", 3))
        points, faces = drawing(name)
        guide = PlantGeom._detect_compound(points, faces)
        @test !isnothing(guide)
        isnothing(guide) && continue
        paths, owners = guide.paths, guide.owners
        @test length(paths) == nblades + 1
        @test length(owners) == length(points)
        @test all(i -> 1 <= i <= length(paths), owners)
        @test all(i -> i in owners, 2:length(paths))
        @test first(paths[1]) == zero(SVector{3,Float64})
        @test all(>(0), diff(first.(paths[1])))
        @test all(path -> first(path) in paths[1], paths[2:end])
        @test all(path -> length(path) >= 2 && all(p -> all(isfinite, p), path) &&
                          all(d -> norm(d) > 0, diff(path)), paths)
        if name == "feaescu"
            @test length(paths[1]) == 2
            @test all(path -> first(path) == last(paths[1]), paths[2:end])
        elseif name == "feujaca"
            @test length(paths[1]) == 13
            @test all(hub -> count(path -> first(path) == hub, paths[2:end]) == 2, paths[1][2:end])
        end
    end

    # A segmented surface, an ordinary lamina and ambiguous, staggered patches.
    for name in ("folpisum", "feumeri", "feufrax31")
        @test isnothing(PlantGeom._detect_compound(drawing(name)...))
    end

    # Repeated vertex IDs for the same common base must not open a crack.
    # This geometry has no explicit petiole triangles.
    function fan(base, angles)
        p = SVector{3,Float64}[]
        f = NTuple{3,Int}[]
        for a in angles
            tip = base + SVector(cosd(a), sind(a), -0.10)
            middle = (base + tip) / 2
            crossblade = SVector(-sind(a), cosd(a), 0.0) * 0.12
            i = length(p)
            append!(p, (base, middle + crossblade, tip, middle - crossblade))
            append!(f, ((i+1, i+2, i+3), (i+1, i+3, i+4)))
        end
        return p, f
    end
    base = SVector(0.5, 0.0, 0.0)
    p, f = fan(base, (-50, 0, 50))
    guide = PlantGeom._detect_compound(p, f)
    @test guide.owners[1:4:end] == [1, 1, 1]
    @test isnothing(PlantGeom._detect_compound(p, [f; [(0, 1, 2)]]))
    @test isnothing(PlantGeom._detect_compound([p; [SVector(Inf, 0.0, 0.0)]], f))
    @test length(guide.paths) == 4
    @test PlantGeom._detect_compound(p .* 0.01, reverse(f)).owners == guide.owners
    @test isnothing(PlantGeom._detect_compound(fan(zero(base), (-50, 0, 50))...))
    @test isnothing(PlantGeom._detect_compound(fan(base, (-50, 0, 50, 57))...))
end
