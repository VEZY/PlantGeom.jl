include(joinpath(@__DIR__, "..", "dev", "index_drawing_guides.jl"))

@testset "Reproduce the guide index from the original triangles" begin
    @test drawing_guide_index() == PlantGeom._GUIDE_INDEX
    @test "feucafe" in [r.name for r in mesh_catalogue(skeleton=:blade)]
    @test "feujaca" in [r.name for r in mesh_catalogue(skeleton=:compound)]
    @test all(r -> r.skeleton === :none, mesh_catalogue(organ=:flower))
    for (name, kind) in PlantGeom._GUIDE_INDEX
        ref = reference_mesh(name)
        rest = reference_mesh(name; bend=0, twist=0)
        p = GeometryBasics.coordinates(ref.mesh)
        @test GeometryBasics.coordinates(rest.mesh) ≈ p
        angles = kind === :compound ? (; bend=30, twist=-10, leaflet_bend=20, leaflet_twist=10) :
                                      (; bend=30, twist=-10)
        posed = reference_mesh(name; angles...)
        q = GeometryBasics.coordinates(posed.mesh)
        @test GeometryBasics.faces(posed.mesh) == GeometryBasics.faces(ref.mesh)
        @test all(v -> all(isfinite, v), q) && !isapprox(p, q)
        @test_throws ArgumentError reference_mesh(name; load=0.1, rigidity=1)
    end
end

@testset "An AMAPSim drawing retains its relief and independent side axes" begin
    name = "feujaca"
    proto = organ_prototype(name; bend=25, twist=14)
    b = proto.bindings
    @test b.leaflets == 24
    angles = [40; zeros(23)]
    rest = reference_mesh(name; bend=25, twist=14)
    tilted = reference_mesh(name; bend=25, twist=14, leaflet_bend=angles)
    p = GeometryBasics.coordinates(rest.mesh)
    q = GeometryBasics.coordinates(tilted.mesh)
    assigned = [b.segments[k].axis for (k, _, _) in b.vertices]
    @test any(i -> p[i] != q[i], findall(==(2), assigned))
    @test all(i -> p[i] == q[i], findall(!=(2), assigned))
    @test_throws ArgumentError reference_mesh(name; leaflet_bend=[10, 25])

    tree = MultiScaleTreeGraph.Node(NodeMTG(:/, :Plant, 1, 1))
    leaf = emit_leaf!(tree; link=:/, length=b.length, width=b.width)
    leaf[:LeafletBend] = angles
    rebuild_geometry!(tree, Dict(:Leaf => proto); root_align=false)
    @test GeometryBasics.coordinates(refmesh_to_mesh(leaf)) ≈ q
    @test leaf[:geometry].point_map === b
end

@testset "Skeleton files from the gallery" begin
    function document(ref, paths, owners; version=1)
        axes = map(eachindex(paths)) do i
            path = paths[i]
            parent = i == 1 ? nothing : 1
            station = i == 1 ? nothing : findfirst(==(first(path)), first(paths))
            (; id=i, role=i == 1 ? "main" : "side", parent, parent_station=station,
               points=i == 1 ? path : path[2:end])
        end
        PlantGeom.JSON.json((; format="PlantGeom.skeleton", version, mesh=ref.name,
            vertex_count=length(GeometryBasics.coordinates(ref.mesh)),
            triangle_count=length(GeometryBasics.faces(ref.mesh)), axes, vertex_axes=owners))
    end
    coords(ref) = GeometryBasics.coordinates(ref.mesh)
    mktempdir() do dir
        file = joinpath(dir, "leaf.skeleton.json")
        for name in ("limbe_helianthus", "feuilos")
            ref = reference_mesh(name)
            @test PlantGeom._guide_kind(name) == :none
            main = [(0,0,0), (0.5,0.01,0.02), (1,0,0)]
            owners = ones(Int, length(coords(ref)))
            text = document(ref, [main], owners)
            write(file, text)
            @test coords(reference_mesh(name; skeleton=file)) == coords(ref)
            pose = reference_mesh(name; skeleton=file, bend=32)
            @test all(p -> all(isfinite, p), coords(pose))
            @test coords(pose) != coords(ref)
            @test GeometryBasics.faces(pose.mesh) == GeometryBasics.faces(ref.mesh)
            @test organ_prototype(name; skeleton=file).bindings.leaflets == 0
            @test_throws ArgumentError reference_mesh(name; skeleton=file, leaflet_bend=20)
            @test_throws ArgumentError reference_mesh(name; skeleton=file, load=1, rigidity=1)
            @test_throws ArgumentError reference_mesh("feucafe"; skeleton=file)
            for bad in (replace(text, name => "other"), document(ref, [main], owners[2:end]),
                        document(ref, [main], owners .+ 1), document(ref, [main[1:1]], owners),
                        document(ref, [main, [(0.8,0,0), (1,1,1)]], owners),
                        document(ref, [[main[1], main[1]]], owners),
                        document(ref, [[main[1], ("0",0,1)]], owners),
                        document(ref, [main], owners; version=2),
                        document(ref, [main], fill(true, length(owners))),
                        document(ref, [main], owners; version=true))
                write(file, bad)
                @test_throws ArgumentError reference_mesh(name; skeleton=file)
            end
        end
        ref = reference_mesh("feujaca")
        guide = PlantGeom._estimate_guide(ref, :compound)
        write(file, document(ref, guide.paths, guide.owners))
        angles = (; bend=26, twist=-12, leaflet_bend=collect(1:24))
        expected = reference_mesh("feujaca"; angles...)
        @test coords(reference_mesh(ref; skeleton=file, angles...)) ≈ coords(expected)
        proto = organ_prototype("feujaca"; skeleton=file, angles...)
        @test proto.bindings.leaflets == 24
        tree = MultiScaleTreeGraph.Node(NodeMTG(:/, :Plant, 1, 1))
        leaf = emit_leaf!(tree; link=:/, length=proto.bindings.length, width=proto.bindings.width)
        rebuild_geometry!(tree, Dict(:Leaf => proto); root_align=false)
        @test GeometryBasics.coordinates(refmesh_to_mesh(leaf)) ≈ coords(expected)
    end
end
