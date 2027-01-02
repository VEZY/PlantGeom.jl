module BotanicalFruitTests

using Test, PlantGeom
using Colors: RGB

bake(m) = botanical_textures(m; resolution=128)

@testset "Fruit skins wrap and can be combined with any pigment" begin
    names = (:coffee, :blueberry, :orange, :apple, :banana, :mango, :cacao, :oil_palm)
    @test all(in(fruit_presets()), names)
    @test_throws ArgumentError fruit_material(:mango; pattern=:unknown)
    @test_throws ArgumentError fruit_material(:apple; pattern=1)
    skins = map(names) do name
        m = fruit_material(name; seed=7)
        @test m == fruit_material(string(name); pattern=string(name), scan=nothing, seed=7)
        @test m.pigment != fruit_material(name; ripeness=0).pigment
        for u in (-0.25f0, 0f0, 0.125f0), v in (0f0, 0.36f0, 0.9f0)
            @test PlantGeom._surface(m, u, v) == PlantGeom._surface(m, u + 1, v)
        end
        # Isolate the pattern by holding all other parameters constant.
        texture = bake(fruit_material(:apple; pattern=name, seed=7))
        @test texture == bake(fruit_material(:apple; pattern=name, seed=7))
        @test texture != bake(fruit_material(:apple; pattern=name, seed=8))
        @test all(map -> !allequal(map), texture)
        texture
    end
    for channel in (:normal, :albedo, :roughness)
        @test allunique(getproperty.(skins, channel))
    end
    scan = BotanicalScan(; roughness=fill(0.25f0, 2, 2))
    coated = bake(fruit_material(:cacao; scan))
    @test allequal(coated.roughness)
    @test coated.normal == bake(fruit_material(:cacao)).normal
end

@testset "Ripening affects markings independently of the pigment palette" begin
    color = RGB(0.6, 0.4, 0.1)
    palette = (color, color)
    for name in (:banana, :mango, :oil_palm)
        early = fruit_material(name; ripeness=0, palette)
        late = fruit_material(name; ripeness=1, palette)
        @test early.pigment == late.pigment
        @test bake(early).albedo != bake(late).albedo
        @test fruit_material(name; color, ripeness=0) == fruit_material(name; color)
    end
    pod = fruit_material(:cacao)
    height(u) = PlantGeom._fruit_surface(pod, u, 0.5f0, 0f0, 0f0)[2]
    @test height(0f0) < height(0.1f0) < height(0.05f0)
end

@testset "Thinning spots preserves their positions and the UV seam" begin
    spot(u, v, density) = PlantGeom._fruit_spot(u, v, 10, 5, UInt32(11), density)
    grid = range(0f0, 1f0; length=129)
    dense = [spot(u, v, 1f0) for u in grid, v in grid]
    sparse = [spot(u, v, 0.5f0) for u in grid, v in grid]
    @test 0 < count(!iszero, sparse) < count(!iszero, dense)
    @test all(iszero(s) || s == d for (s, d) in zip(sparse, dense))
    @test dense[1, :] ≈ dense[end, :] atol=2f-5
end

@testset "Original coffee wax and microrelief" begin
    m = cherry_material(; ripeness=0.73, seed=19)
    @test m == BotanicalMaterial(:cherry, m.pigment, 0.32f0, 0.35f0, 0.14f0, 0, 0, 19)
    for u in (0.17f0, 0.71f0), v in (0.29f0, 0.91f0)
        fine = PlantGeom._grain(u, v, 173, 93, m.seed ⊻ 0xbaadf00d)
        noise = 0.68f0 * PlantGeom._grain(u, v, 9, 5, m.seed) +
            0.32f0 * PlantGeom._grain(u, v, 32, 16, m.seed ⊻ 0xd1b54a35)
        wax = noise + 0.15f0 * fine
        pigment = m.pigment .* (1 .+ wax * Float32[0.34, 0.44, 0.29])
        color, height, delta = PlantGeom._surface(m, u, v)
        @test color == pigment
        @test height == 0.18f0 * noise + 0.053f0 * fine
        @test delta == 0.038f0 * wax
    end
end

end
