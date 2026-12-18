@testset "Explicit midrib on an irregular blade" begin
    # Uneven spacing, nodes off the midrib and different elevations on either side.
    points = GeometryBasics.Point{3,Float64}[
        (0,0,0), (0.25,0.2,0.1), (0.25,-0.1,0.03), (0.7,0,-0.15), (1,0,-0.25),
    ]
    faces = [GeometryBasics.TriangleFace(f...) for f in ((1,2,3), (2,4,3), (3,4,5))]
    ref = RefMesh("blade", GeometryBasics.Mesh(points, faces))
    midrib = [(0,0,0), (0.25,0,0), (1,0,-0.25)]
    developed = 0.25 + hypot(0.75, 0.25)
    coords(r) = GeometryBasics.coordinates(r.mesh)
    pose(; kwargs...) = reference_mesh(ref; skeleton=midrib, kwargs...)
    @test coords(pose()) == points
    @test coords(pose(length=2developed, width=0.6)) ≈ 2 .* points
    @test coords(pose(twist=50))[[1,4,5]] ≈ points[[1,4,5]]
    @test coords(pose(twist=90developed/0.25))[2] ≈ [0.25,-0.1,0.2]
    bent = pose(bend=30)
    @test GeometryBasics.faces(bent.mesh) == faces
    @test coords(bent)[1:3] ≈ points[1:3]
    @test last(coords(bent))[3] < last(points)[3]
    @test norm(last(coords(bent)) - [0.25,0,0]) ≈ developed - 0.25
    @test coords(ref) == points
    @test_throws ArgumentError pose(load=0.01, rigidity=1)
    loaded = pose(load=0.01, rigidity=1, assume_unloaded=true)
    @test last(coords(loaded))[3] < last(points)[3]
    # The joint is 0.5 m from midpoint to midpoint. Its downstream
    # 0.75 m of blade supplies the moment of a uniform line load.
    straight = [(0,0,0), (0.25,0,0), (1,0,0)]
    flat_points = copy(points)
    flat_points[end] = GeometryBasics.Point3d(1,0,0)
    flat = RefMesh("flat", GeometryBasics.Mesh(flat_points, faces))
    weighted = reference_mesh(flat; skeleton=straight, load=0.1, rigidity=1, assume_unloaded=true)
    rotation = 0.1 * 0.75^2 / 2 * 0.5
    @test last(coords(weighted))[3] ≈ -0.75 * sin(rotation)
    @test coords(pose(load=0, rigidity=1, assume_unloaded=true)) == points
    for bad in ([], [(1,0,0), (2,0,0)], [(0,0,0), (0.5,0,0)],
                [(0,0,0), (0.2,1,0), (1,0,0)], [(0,0,0), (0,0,1), (1,0,0)])
        @test_throws ArgumentError reference_mesh(ref; skeleton=bad)
    end
    @test_throws ArgumentError reference_mesh(ref; skeleton=[(0,0,0), (1,0,0)], bend=1)

    tree = MultiScaleTreeGraph.Node(NodeMTG(:/, :Plant, 1, 1))
    leaf = emit_leaf!(tree; link=:/, length=developed, width=0.3)
    proto = organ_prototype(ref; skeleton=midrib, twist=10)
    leaf[:LeafTwist] = 50
    rebuild_geometry!(tree, Dict(:Leaf => proto); root_align=false)
    geom = leaf[:geometry]
    @test geom.ref_mesh === ref
    @test geom.point_map.guide.bindings === proto.guide.bindings
    @test geom.point_map(points[2]) ≈ coords(pose(twist=50))[2]
    @test GeometryBasics.coordinates(refmesh_to_mesh(leaf)) ≈ coords(pose(twist=50))
    leaf[:LeafLoad], leaf[:LeafRigidity] = 0.01, 1.0
    @test_throws ArgumentError rebuild_geometry!(tree, Dict(:Leaf => proto); root_align=false)
end

@testset "Compact leaf poses and lobed outline" begin
    tree = MultiScaleTreeGraph.Node(NodeMTG(:/, :Plant, 1, 1))
    leaf = emit_leaf!(tree; link=:/, length=1.0, width=0.65)
    proto = organ_prototype(:lobed; bend=30, twist=15)
    rebuild_geometry!(tree, Dict(:Leaf => proto); root_align=false)
    # No per-instance segment vectors, even when the blade bends and twists.
    @test isbits(leaf[:geometry].point_map)
    @test sizeof(leaf[:geometry].point_map) < 128
    points = GeometryBasics.coordinates(reference_mesh(:lobed).mesh)
    @test maximum(p -> p[2], points) ≈ 0.325
    @test length(points) == 143
    expected = GeometryBasics.coordinates(reference_mesh(:lobed; bend=30, twist=15).mesh)
    @test GeometryBasics.coordinates(refmesh_to_mesh(leaf)) == expected
end
