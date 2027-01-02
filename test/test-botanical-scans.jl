module BotanicalScanTests

using Test, PlantGeom
using Colors: RGB, Gray
using MultiScaleTreeGraph
import PlantGeom: JSON, N0f8

@testset "Scan channels, linear mixing and tangent normals" begin
    rgb = RGB{N0f8}
    red, green, black = rgb(1, 0, 0), rgb(0, 1, 0), rgb(0, 0, 0)
    colors = [red green; green black]
    rough = Gray.([0.25 0.75; 1.0 0.0])
    norm = fill(RGB(0.5, 0.8, 0.9), 2, 2)
    scan = BotanicalScan(; albedo=colors, normal=norm, roughness=rough)
    recolored = BotanicalScan(scan; color_weight=0.25)
    @test recolored.albedo === scan.albedo
    @test recolored.normal === scan.normal
    @test recolored.roughness === scan.roughness
    @test recolored.normal_weight == 1
    @test recolored.color_weight == 0.25
    @test BotanicalScan(recolored; strength=0.5).color_weight == 0.5
    @test_throws ArgumentError BotanicalScan(scan; normal_weight=-1)
    colors[1, 1] = black
    bake(material) = botanical_textures(material; resolution=8)
    for maker in (leaf_material, fruit_material, bark_material)
        original = bake(maker())
        off = BotanicalScan(; normal=norm, albedo=colors, roughness=rough, strength=0)
        @test bake(maker(; scan=off)) == original
        @test bake(maker(; scan)) == bake(maker(; scan))
        @test all(==(rgb(0.5, 0.8, 0.9)), bake(maker(; scan)).normal)
        only_rough = bake(maker(; scan=BotanicalScan(; roughness=rough)))
        @test only_rough.albedo == original.albedo
        @test only_rough.normal == original.normal
        @test only_rough.roughness != original.roughness
    end
    maps = bake(leaf_material(; scan))
    @test maps.albedo[1, 1] == red
    @test maps.albedo[1, end] == green
    @test maps.albedo[end, end] == black
    @test maps.roughness[1, 1] == rgb(1, 0.25, 0)
    @test maps.roughness[end, end] == rgb(1, 0, 0)
    @test maps.albedo[1, 4].r ≈ PlantGeom._srgb_channel(0.625f0) atol=0.005
    dx = BotanicalScan(; normal=norm, normal_format=:directx)
    @test all(==(rgb(0.5, 0.2, 0.9)), bake(leaf_material(; scan=dx)).normal)

    tiles = BotanicalScan(; albedo=colors, repeat=(2, 1))
    tiled = bake(bark_material(; scan=tiles))
    @test tiled.albedo[:, 1:4] == tiled.albedo[:, 5:8]
    half = BotanicalScan(; albedo=fill(red, 1, 1), color_weight=0.5,
        roughness=rough, roughness_weight=0)
    mixed = bake(fruit_material(; color=black, scan=half))
    @test all(c -> isapprox(c.r, 0.735; atol=0.003), mixed.albedo)
    @test mixed.roughness == bake(fruit_material()).roughness
    @test_throws ArgumentError BotanicalScan()
    @test_throws ArgumentError BotanicalScan(; normal=norm, strength=1.1)
    @test_throws ArgumentError BotanicalScan(; albedo=colors, repeat=(0, 1))
    @test_throws ArgumentError BotanicalScan(; roughness=fill(NaN, 1, 1))
    @test_throws ArgumentError BotanicalScan(; normal=norm, normal_format=:rgb)
    @test_throws ArgumentError BotanicalScan(; albedo=colors[1:0, :])
    @test_throws ArgumentError bark_material(; scan=:unknown)
end

@testset "Registered leaf faces and pigment changes" begin
    front = BotanicalScan(; albedo=fill(RGB(0.35, 0.44, 0.22), 2, 3),
        roughness=fill(0.25, 2, 3), reference=:mean)
    back = BotanicalScan(; albedo=fill(RGB(0.55, 0.61, 0.31), 2, 3),
        roughness=fill(0.8, 2, 3), reference=RGB(0.35, 0.44, 0.22))
    maps(m, side=:front) = botanical_textures(m; side, resolution=64)
    leaf(t, s=0) = leaf_material(; scan=front, back_scan=back, age=t, senescence=s)
    @test maps(leaf_material(; scan=front), :back) == maps(leaf_material(; scan=front))
    @test maps(leaf_material(; back_scan=back)) == maps(leaf_material())
    @test maps(leaf(1)).albedo == maps(leaf_material()).albedo
    @test maps(leaf(1), :back).albedo[12, 6].g > maps(leaf(1)).albedo[12, 6].g
    for (side, r) in ((:front, 0.25), (:back, 0.8))
        young, mature, old = maps(leaf(0), side), maps(leaf(1), side), maps(leaf(1, 0.7), side)
        @test allunique([young.albedo, mature.albedo, old.albedo])
        @test mature.normal == young.normal == old.normal
        @test all(p -> p.g == N0f8(r), mature.roughness)
    end
    for p in (:apple, :mango)
        skin = BotanicalScan(; albedo=[RGB(0.6, 0.35, 0.2) RGB(0.3, 0.1, 0.09)],
            reference=:mean)
        green = maps(fruit_material(p; ripeness=0, scan=skin))
        ripe = maps(fruit_material(p; ripeness=1, scan=skin))
        @test green.albedo != ripe.albedo
        @test green.albedo[1, 1].g > green.albedo[1, 1].r
        @test green.albedo[1, 1].r < ripe.albedo[1, 1].r
        @test BotanicalScan(skin; strength=0.25).reference == skin.reference
        @test isnothing(BotanicalScan(skin; reference=nothing).reference)
    end
    @test_throws ArgumentError maps(leaf(1), :unknown)
    @test_throws ArgumentError leaf_material(; back_scan=:unknown)
    @test_throws ArgumentError BotanicalScan(; roughness=ones(2, 2), reference=:mean)
    @test_throws ArgumentError BotanicalScan(front; reference=:invalid)
    @test_throws ArgumentError BotanicalScan(front; reference=RGB(1, 0, 0))
end

@testset "Scan export and automatic selection" begin
    tree = Node(NodeMTG(:/, :Plant, 1, 1), Dict{Symbol,Any}())
    ref = reference_mesh(:berry)
    for (i, sym) in enumerate((:Apple, :Banana, :Mango, :CacaoPod, :OilPalmFruit))
        Node(i + 1, tree, NodeMTG(:+, sym, i, 2),
            Dict{Symbol,Any}(:geometry => PlantGeom.Geometry(ref_mesh=ref)))
    end
    @test [p.material for p in botanical_meshes(tree)] ==
        fruit_material.([:apple, :banana, :mango, :cacao, :oil_palm])
    scan = BotanicalScan(; roughness=fill(0.45f0, 2, 2))
    original = copy(ref.mesh.position)
    parts = botanical_meshes(tree; materials=fruit_material(:mango; scan))
    mktempdir() do dir
        file = write_glb(joinpath(dir, "scan.glb"), parts; resolution=32)
        doc = open(file) do io
            seek(io, 12)
            n = Int(ltoh(read(io, UInt32)))
            read(io, 4)
            JSON.parse(String(read(io, n)))
        end
        @test [n.extras.plantgeom_id for n in doc.nodes] == 2:6
        @test length(doc.materials) == 1
        @test length(doc.images) == 3
    end
    @test ref.mesh.position == original
end

end
