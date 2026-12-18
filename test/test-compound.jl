@testset "Leaflets follow a carrier and bend in their local frame" begin
    for (name, count, stations) in ((:pinnate, 7, 4), (:palmate, 5, 1))
        p = (; length=0.25, width=0.18)
        rest = reference_mesh(name; p...).mesh
        axis = reference_mesh(name; p..., bend=42, twist=31).mesh
        pose = reference_mesh(name; p..., bend=42, twist=31, leaflet_bend=25, leaflet_twist=-23).mesh
        @test GeometryBasics.faces(rest) == GeometryBasics.faces(axis) == GeometryBasics.faces(pose)
        original, carrier, deformed = GeometryBasics.coordinates.((rest, axis, pose))
        @test collect(last(original)) ≈ [p.length, 0, 0]
        @test Tuple(first(deformed)) == (0, 0, 0)
        @test all(GeometryBasics.faces(rest)) do f
            a, b, c = (original[i] for i in f)
            norm(cross(b-a, c-a)) > 0
        end
        bindings = PlantGeom._compound_bindings(name)
        roots = Int[findfirst(b -> b[3] == i, bindings) for i in 1:count]
        @test length(unique(deformed[roots])) == stations
        @test carrier[roots] == deformed[roots]
        @test all(i -> carrier[i] == deformed[i], findall(b -> iszero(b[3]), bindings))
        for i in 1:count
            base, tip = roots[i], findlast(b -> b[3] == i, bindings)
            @test norm(carrier[tip] - carrier[base]) ≈ norm(original[tip] - original[base])
            @test deformed[tip] != carrier[tip]
            @test norm(deformed[tip] - deformed[base]) < norm(carrier[tip] - carrier[base])
        end

        # Reconstruction stores only the pose and a reference to shared bindings.
        proto = organ_prototype(name; bend=42, twist=31)
        plant = MultiScaleTreeGraph.Node(NodeMTG(:/, :Plant, 1, 1))
        leaf = emit_leaf!(plant; link=:/, p...)
        leaf[:LeafletBend] = 25
        leaf[:LeafletTwist] = -23
        rebuild_geometry!(plant, Dict(:Leaf => proto); root_align=false)
        @test leaf[:geometry].ref_mesh === proto.ref_mesh
        @test leaf[:geometry].point_map === proto.bindings
        @test GeometryBasics.coordinates(refmesh_to_mesh(leaf)) ≈ deformed
    end
    @test_throws ArgumentError reference_mesh(:pinnate; width=-1)
    @test_throws ArgumentError reference_mesh(:palmate; length=Inf)
    @test_throws ArgumentError organ_prototype(:pinnate; leaflet_bend=NaN)
end

@testset "Asymmetric leaflet layout and individual angles" begin
    layout = [(u=0.32, dx=0.12, dy=-0.42, halfwidth=0.09),
              (u=0.58, dx=0.17, dy=0.45, halfwidth=0.10),
              (u=1.0, dx=0.5, dy=0.0, halfwidth=0.12)]
    shape = (; carrier=0.5, leaflets=layout)
    proto = organ_prototype(:pinnate; shape..., leaflet_bend=[0, 25, 0])
    vertices = proto.bindings.vertices
    @test unique(b[3] for b in vertices) == [0, 1, 2, 3]
    points = GeometryBasics.coordinates(proto.ref_mesh.mesh)
    dirs = (; leaflet_bend=[0, 25, 0], leaflet_twist=(0, 0, 20))
    posed = reference_mesh(:pinnate; shape..., dirs...).mesh
    changed = GeometryBasics.coordinates(posed)
    for (i, leaf) in enumerate(layout)
        ids = findall(b -> b[3] == i, vertices)
        base, tip = first(ids), last(ids)
        @test collect(points[base]) ≈ [0.5 * leaf.u, 0, 0]
        @test collect(points[tip]) ≈ [0.5 * leaf.u + leaf.dx, 0.62 * leaf.dy, 0]
        @test changed[base] == points[base]
        @test (changed[ids] != points[ids]) == (i != 1)
        @test (changed[tip] != points[tip]) == (i == 2)
    end
    plant = MultiScaleTreeGraph.Node(NodeMTG(:/, :Plant, 1, 1))
    leaf = emit_leaf!(plant; link=:/, length=1.0, width=0.62)
    leaf[:LeafletTwist] = [0, 0, 20]
    rebuild_geometry!(plant, Dict(:Leaf => proto); root_align=false)
    @test GeometryBasics.coordinates(refmesh_to_mesh(leaf)) ≈ changed

    @test_throws ArgumentError reference_mesh(:pinnate; carrier=0)
    @test_throws ArgumentError reference_mesh(:palmate; carrier=1.2)
    @test_throws ArgumentError reference_mesh(:palmate; leaflet_bend=[10, 5])
    @test_throws ArgumentError organ_prototype(:pinnate; shape..., leaflet_twist=(1, 2, Inf))
    @test_throws ArgumentError reference_mesh(:pinnate; leaflets=[])
    @test_throws ArgumentError reference_mesh(:pinnate; leaflets=[(u=0.5, dx=0.4)])
    for invalid in ((u=1.1,), (dx=0, dy=0), (dy=NaN,), (halfwidth=-0.1,))
        @test_throws ArgumentError organ_prototype(:pinnate; leaflets=[merge(layout[1], invalid)])
    end
end
