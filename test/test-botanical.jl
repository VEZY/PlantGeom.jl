module BotanicalTests

using Test, PlantGeom, MultiScaleTreeGraph, Unitful
import GeometryBasics as GB
import CairoMakie
using Colors: RGB

@testset "Fruit presets and ripening palettes" begin
    @test all(in(fruit_presets()), (:coffee, :blueberry, :orange))
    @test fruit_material() == cherry_material() == fruit_material("coffee")
    for r in (0, 0.02, 0.17, 0.5, 0.87, 1)
        t = 2 * Float32(r)
        original = max(1 - t, 0) * Float32[0.080, 0.19, 0.007] +
            (1 - abs(t - 1)) * Float32[0.48, 0.16, 0.008] +
            max(t - 1, 0) * Float32[0.46, 0.007, 0.008]
        m = fruit_material(:coffee; ripeness=r, seed=3)
        @test m.pigment == original
        @test m == cherry_material(; ripeness=r, seed=3)
        @test (m.kind, m.roughness, m.relief, m.coat) == (:cherry, 0.32f0, 0.35f0, 0.14f0)
    end
    blue = fruit_material(:blueberry)
    orange = fruit_material("orange")
    @test blue.pigment[3] > blue.pigment[2] > blue.pigment[1]
    @test orange.pigment[1] > orange.pigment[2] > orange.pigment[3]
    @test blue.roughness > orange.roughness > cherry_material().roughness
    @test blue.relief < cherry_material().relief < orange.relief
    @test blue.coat == 0
    @test fruit_material(:blueberry; coat=0.25).coat == 0.25f0

    palette = [RGB(0, 1, 0), RGB(1, 0, 0), RGB(0, 0, 1), RGB(1, 1, 0)]
    for (i, c) in enumerate(palette)
        m = fruit_material(:orange; palette, ripeness=(i - 1) / 3)
        @test m.pigment == fruit_material(; color=c).pigment
        @test m.relief == orange.relief
    end
    mid = fruit_material(; palette=Tuple(palette[1:2]), ripeness=0.5)
    @test mid.pigment == Float32[0.5, 0.5, 0]
    @test fruit_material(; color=palette[2], ripeness=0) == fruit_material(; color=palette[2])
    @test_throws ArgumentError fruit_material(:unknown)
    @test_throws ArgumentError fruit_material(; palette=palette[1:1])
    @test_throws ArgumentError fruit_material(; palette=(1, 2))
    @test_throws ArgumentError fruit_material(; palette, color=palette[2])
    @test_throws ArgumentError fruit_material(:blueberry; ripeness=NaN)
    @test_throws ArgumentError fruit_material(:orange; coat=1.1)

    tree = Node(NodeMTG(:/, :Plant, 1, 1), Dict{Symbol,Any}())
    ref = reference_mesh(:berry)
    for (i, name) in enumerate((:Blueberry, :Orange, :CoffeeCherry))
        Node(i + 1, tree, NodeMTG(:+, name, i, 2),
            Dict{Symbol,Any}(:geometry => PlantGeom.Geometry(ref_mesh=ref)))
    end
    parts = botanical_meshes(tree)
    @test [p.material for p in parts] == [blue, orange, cherry_material()]
    @test all(p -> p.mesh.uv == first(parts).mesh.uv, parts)
end

@testset "Procedural textures" begin
    mature = leaf_material()
    young = leaf_material(age=0)
    @test young.pigment[2] > mature.pigment[2]
    @test cherry_material(ripeness=0).pigment[2] > cherry_material().pigment[2]
    @test cherry_material().pigment[1] > cherry_material(ripeness=0).pigment[1]
    @test PlantGeom.material_single_color(bark_material(color=RGB(0.8, 0.6, 0.2))) ==
        RGB{PlantGeom.N0f8}(0.8, 0.6, 0.2)
    @test_throws ArgumentError leaf_material(age=-0.1)
    @test_throws ArgumentError leaf_material(veins=-1)
    @test_throws ArgumentError cherry_material(ripeness=1.1)
    @test_throws ArgumentError bark_material(relief=NaN)
    @test_throws ArgumentError botanical_textures(mature; resolution=0)
    bake(m) = botanical_textures(m; resolution=128)
    maps = bake(mature)
    @test maps == bake(mature)
    @test maps != bake(leaf_material(seed=1))
    @test maps.normal == bake(young).normal
    @test maps.albedo != bake(young).albedo
    @test maps.albedo != bake(leaf_material(veins=0)).albedo
    @test maps.albedo[32, 63].r > maps.albedo[20, 63].r
    for m in (mature, cherry_material(), bark_material())
        tex = bake(m)
        @test all(map -> size(map) == (64, 128), tex)
        @test all(c -> c.b == 0 && c.r == 1, tex.roughness)
        @test !allequal(tex.albedo)
        @test !allequal(tex.normal)
        @test !allequal(tex.roughness)
        @test all(tex.normal) do c
            isapprox(sum(x -> (2Float32(x) - 1)^2, (c.r, c.g, c.b)), 1; atol=0.015)
        end
    end
    @test allequal(bake(leaf_material(relief=0)).normal)
end

@testset "Botanical MTG snapshot and Makie" begin
    tree = Node(NodeMTG(:/, :Plant, 1, 1), Dict{Symbol,Any}())
    leaf = lamina_mesh(12, 4)
    berries = reference_mesh(:berry)
    geom = PlantGeom.Geometry(ref_mesh=RefMesh("blade", leaf),
        transformation=PlantGeom.Translation(1.0, 0.0, 0.0))
    node = Node(12, tree, NodeMTG(:+, :Leaf, 1, 2), Dict{Symbol,Any}(:geometry => geom))
    Node(31, tree, NodeMTG(:+, :Fruit, 2, 2),
        Dict{Symbol,Any}(:geometry => PlantGeom.Geometry(ref_mesh=berries)))
    geometry = copy(leaf.position)
    attrs = copy(get_attributes(tree))
    parts = botanical_meshes(tree)
    @test [p.id for p in parts] == [12, 31]
    @test [p.material for p in parts] == [leaf_material(), cherry_material()]
    @test parts[1].mesh.position == GB.Point3f.(refmesh_to_mesh(node).position)
    @test only(botanical_meshes(tree; symbol=:Fruit)).id == 31
    @test only(botanical_meshes(tree; filter_fun=n -> node_id(n) == 12)).id == 12
    palette(n) = symbol(n) == :Leaf ? leaf_material(age=0.1) : nothing
    @test only(botanical_meshes(tree; materials=palette)).material == leaf_material(age=0.1)
    @test_throws ArgumentError botanical_meshes(tree; materials=:invalid)
    scene = CairoMakie.Scene()
    plot = plantviz!(scene, tree; materials=:auto, texture_resolution=64)
    @test length(plot.plots) == 2
    expected = botanical_textures(leaf_material(); resolution=64).albedo
    @test RGB{PlantGeom.N0f8}.(plot.plots[1].color[]) == expected
    grouped = plantviz!(scene, [parts[1], parts[1]]; texture_resolution=64)
    @test length(grouped.plots) == 1
    @test length(grouped.plots[1][1][].faces) == 2length(leaf.faces)
    @test leaf.position == geometry
    @test get_attributes(tree) == attrs
    @test node[:geometry] === geom
    mktempdir() do dir
        a, b = joinpath(dir, "a.glb"), joinpath(dir, "b.glb")
        write_glb(a, tree; resolution=32, meters_per_unit=0.01)
        write_glb(b, parts; resolution=32, meters_per_unit=0.01)
        @test read(a) == read(b)
        prepared = prepare_scene(tree; units=SceneUnits(length=u"cm"))
        textured = plantviz!(scene, prepared; materials=:auto, texture_resolution=64)
        @test length(textured.plots) == 2
        @test_throws ArgumentError plantviz!(scene, prepared; materials=:auto, ground=:auto)
        @test_throws ArgumentError plantviz!(scene, parts; ground=true)
        write_glb(b, prepared; resolution=32)
        write_glb(a, parts; resolution=32, meters_per_unit=0.01, owners=source_owners(prepared))
        @test read(a) == read(b)
        # This OPF has as many vertices as faces in one material group.
        opf = read_opf(joinpath(@__DIR__, "files", "simple_plant.opf"))
        figure, _, _ = plantviz(opf; materials=:auto, texture_resolution=64)
        file = joinpath(dir, "plant.png")
        CairoMakie.save(file, figure)
        @test filesize(file) > 0
    end
end

end
