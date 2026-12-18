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
