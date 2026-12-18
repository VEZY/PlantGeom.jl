@testset "Leaf references and developed length" begin
    coords(mesh) = GeometryBasics.coordinates(mesh)
    centers(v) = vcat(v[1:1], v[3:3:end-1], v[end:end])
    for name in (:cereal, :broadleaf)
        template = PlantGeom._leaf_reference(name)
        points = coords(template.mesh)
        @test Tuple(first(points)) == (0.0, 0.0, 0.0)
        @test collect(last(points)) ≈ [1.0, 0.0, 0.0]
        @test maximum(p -> p[2], points) ≈ (name === :cereal ? 0.05 : 0.235)
        @test all(GeometryBasics.faces(template.mesh)) do f
            a, b, c = (points[i] for i in f)
            cross(b-a, c-a)[3] > 0
        end

        bent = coords(PlantGeom._leaf_mesh(name; length=0.5, width=0.1, bend=32, twist=45))
        spine = centers(bent)
        @test first(spine) == first(points)
        @test sum(norm, diff(spine)) ≈ 0.5
        @test spine[2][2] == spine[2][3] == 0
        @test 0 < spine[end][1] < 0.5
        @test spine[end][3] < 0
        @test last(diff(spine))[3] / last(diff(spine))[1] ≈ -tand(32)
        @test maximum(i -> norm(bent[i+1] - bent[i-1]), 3:3:length(bent)-1) ≈ 0.1

        # Twisting the section leaves the midrib unchanged.
        plain = coords(PlantGeom._leaf_mesh(name; length=0.5, width=0.1, bend=32))
        @test centers(plain) == spine
        @test plain[4] != bent[4]
        rest = coords(PlantGeom._leaf_mesh(name; length=0.5, width=0.1,
                                         rest_bend=32, load=0, rigidity=1))
        @test rest == plain
    end
    @test_throws ArgumentError PlantGeom._leaf_prototype(:flower)
    @test_throws ArgumentError PlantGeom._leaf_prototype(:cereal; bend=1, rest_bend=2)
    @test_throws ArgumentError PlantGeom._leaf_prototype(:cereal; load=1)
    @test_throws ArgumentError PlantGeom._leaf_prototype(:broadleaf; rigidity=1)
    @test_throws ArgumentError PlantGeom._leaf_prototype(:broadleaf; rigidity=0, load=1)
    @test_throws ArgumentError PlantGeom._leaf_prototype(:broadleaf; rigidity=1, load=-1)
    @test_throws ArgumentError PlantGeom._leaf_prototype(:broadleaf; bend=0, load=0, rigidity=1)
    @test_throws ArgumentError PlantGeom._leaf_prototype(:cereal; twist=Inf)
    @test_throws ArgumentError PlantGeom._leaf_mesh(:cereal; length=-1)
end

@testset "Leaf reconstruction in a world gravity field" begin
    tree = MultiScaleTreeGraph.Node(NodeMTG(:/, :Plant, 1, 1))
    leaf = MultiScaleTreeGraph.Node(tree, NodeMTG(:/, :Leaf, 1, 2))
    leaf[:Length] = 1.0
    leaf[:Width] = 0.2
    leaf[:Thickness] = 0.001
    leaf[:XX], leaf[:YY], leaf[:ZZ] = 1.0, 2.0, 3.0
    proto = PlantGeom._leaf_prototype(:broadleaf; load=0.01, rigidity=1.0)
    @test :load in (p.name for p in available_parameters(proto))
    function place(; kw...)
        reconstruct_geometry_from_attributes!(tree, Dict(:Leaf => proto);
                                              root_align=false, kw...)
        GeometryBasics.coordinates(refmesh_to_mesh(leaf))
    end
    initial = place()
    @test leaf[:geometry].ref_mesh === proto.ref_mesh
    @test Tuple(first(initial)) == (1.0, 2.0, 3.0)
    # A horizontal beam with n segments and a clamped first segment has
    # tip sag qL^4/(8EI) × (1 - 1/n)^2 to first order in the load.
    n = PlantGeom._LEAF_SEGMENTS
    sag = (0.01 / 8) * (1 - 1/n)^2
    @test 3 - last(initial)[3] ≈ sag rtol=1e-5
    @test place() == initial
    leaf[:Thickness] = 0.9
    @test place() == initial
    leaf[:XEuler] = 180.0
    @test last(place()) ≈ last(initial)
    leaf[:XEuler] = 90.0
    @test last(place()) ≈ last(initial)
    leaf[:XEuler] = 0.0
    leaf[:YEuler] = -90.0
    @test collect(last(place())) ≈ [1.0, 2.0, 4.0]

    leaf[:YEuler] = 0.0
    leaf[:LeafLoad] = 0.0
    @test collect(last(place())) ≈ [2.0, 2.0, 3.0]
    @test last(place(; prototype_overrides=(load=0.01,))) ≈ last(initial)
    @test_throws ArgumentError place(; prototype_overrides=(bend=3.0,))
    @test_throws ArgumentError place(; convention=default_geometry_convention())
end
