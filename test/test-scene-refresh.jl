@testset "Partial scene assembly" begin
    function equivalent(scene; kwargs...)
        reference = prepare_scene(scene.mtg; domain=scene.scene_xy_bounds, units=scene.units,
            source_path=scene.source_path, kwargs...)
        @test GeometryBasics.coordinates(scene.merged_mesh) ==
            GeometryBasics.coordinates(reference.merged_mesh)
        @test GeometryBasics.faces(scene.merged_mesh) == GeometryBasics.faces(reference.merged_mesh)
        @test scene.face2node == reference.face2node
        @test isequal(scene.nodes, reference.nodes)
    end
    # The unreferenced fourth point still contributes to the offset of the next mesh.
    mesh = GeometryBasics.Mesh(
        GeometryBasics.Point{3,Float64}[(0,0,0), (1,0,0), (0,1,0), (2,1,0)],
        [GeometryBasics.TriangleFace{Int}(1,2,3)],
    )
    scene = make_scene(domain=(-1.,-1.,5.,5.), source_path="growth.scene",
                       compute_area=false, compute_barycenter=false) do builder
        for i in 1:3
            add_object!(builder, mesh; id=i, group="canopy", type="Leaf", at=(0.,0.,Float64(i)))
        end
    end
    original = copy(GeometryBasics.coordinates(scene.merged_mesh))
    roots = collect(children(scene.mtg))
    a, b, c = only.(children.(roots))
    next = refresh_scene(scene; changed_nodes=Int[])
    @test next !== scene && next.mtg === scene.mtg
    @test next.face2node !== scene.face2node
    @test next.source_path == scene.source_path
    @test next.scene_xy_bounds == scene.scene_xy_bounds
    @test next.units == scene.units
    equivalent(next)

    # Replace one geometry with a reflected instance and shrink its vertex block.
    triangle = GeometryBasics.Mesh(GeometryBasics.coordinates(mesh)[1:3], GeometryBasics.faces(mesh))
    b[:geometry] = PlantGeom.Geometry(ref_mesh=RefMesh("replacement", triangle),
        transformation=scale3(-1.,1.,1.))
    reflected = refresh_scene(next; changed_nodes=Int[])
    equivalent(reflected)
    @test Tuple(GeometryBasics.faces(reflected.merged_mesh)[2]) == (5,7,6)
    @test Tuple(last(GeometryBasics.faces(reflected.merged_mesh))) == (8,9,10)

    # Editing a mutable geometry in place requires its MTG id.
    b[:geometry].transformation = scale3(2.,1.,1.)
    changed = refresh_scene(reflected; changed_nodes=[MultiScaleTreeGraph.node_id(b)])
    equivalent(changed)
    @test GeometryBasics.coordinates(scene.merged_mesh) == original

    MultiScaleTreeGraph.prune!(first(roots))
    pruned = refresh_scene(changed; changed_nodes=Int[], compute_area=false,
        source_topology_id=false)
    equivalent(pruned; compute_area=false, source_topology_id=false)
    @test Tuple(last(GeometryBasics.faces(pruned.merged_mesh))) == (4,5,6)

    # Custom geometry is materialized once, then its unchanged block is reused.
    calls = Ref(0)
    mapper = p -> (calls[] += 1; p)
    c[:geometry] = PointMappedGeometry(RefMesh("mapped", triangle), mapper)
    mapped = refresh_scene(pruned; changed_nodes=Int[])
    @test calls[] == 3
    reused = refresh_scene(mapped; changed_nodes=Int[])
    @test calls[] == 3
    equivalent(reused)

    # A manually grafted subtree might reuse an MTG id from a different tree.
    setfield!(c, :id, MultiScaleTreeGraph.node_id(b))
    @test_throws ArgumentError refresh_scene(reused; changed_nodes=Int[])
    repaired = prepare_scene(scene.mtg; relabel_ids=true)
    equivalent(refresh_scene(repaired; changed_nodes=Int[]))
end
