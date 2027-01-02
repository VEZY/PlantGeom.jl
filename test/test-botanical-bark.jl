module BotanicalBarkTests

using Test, PlantGeom
using Colors: RGB

@testset "Bark presets and overrides" begin
    @test bark_presets() == (:generic, :birch, :oak, :pine, :eucalyptus, :oil_palm)
    generic = bark_material()
    @test generic == bark_material("generic") == bark_material(; pattern=:generic)
    @test generic.kind == :bark
    @test generic.pigment == Float32[0.13, 0.072, 0.025]
    @test (generic.roughness, generic.relief) == (0.6f0, 0.75f0)
    mixed = bark_material("birch"; pattern="pine", seed=3)
    @test mixed.pattern === :pine
    @test mixed.seed == 3
    @test mixed.pigment == bark_material(:birch).pigment
    @test mixed.roughness == bark_material(:birch).roughness
    @test mixed.relief == bark_material(:birch).relief
    custom = bark_material(:oak; color=RGB(0, 1, 0), roughness=0.1, relief=0)
    @test custom.pigment == Float32[0, 1, 0]
    @test custom.roughness == 0.1f0
    @test allequal(botanical_textures(custom; resolution=64).normal)
    @test_throws ArgumentError bark_material(:unknown)
    @test_throws ArgumentError bark_material(:oak; pattern=:leaf)
    @test_throws ArgumentError bark_material(:pine; relief=-1)
    @test_throws ArgumentError bark_material(:birch; roughness=Inf)
end

@testset "Original longitudinal grain" begin
    for seed in (0, 1, 23), u in (0.02f0, 0.41f0, 0.91f0), v in (0.07f0, 0.63f0)
        m = bark_material(; seed)
        fine = PlantGeom._grain(u, v, 173, 93, m.seed ⊻ 0xbaadf00d)
        noise = 0.68f0 * PlantGeom._grain(u, v, 9, 5, m.seed) +
            0.32f0 * PlantGeom._grain(u, v, 32, 16, m.seed ⊻ 0xd1b54a35)
        x = u + 0.012f0 * noise
        g = 0.62f0 * PlantGeom._grain(x, v, 22, 4, m.seed) +
            0.38f0 * PlantGeom._grain(x, v, 81, 11, m.seed ⊻ 0x21f0aaad)
        expected = (m.pigment * (1 + 0.8f0 * g + 0.25f0 * fine)^2,
            0.34f0 * g + 0.075f0 * fine, -0.12f0 * g)
        @test PlantGeom._surface(m, u, v) == expected
    end
end

@testset "Cylindrical bark patterns" begin
    # Keep the pigment and optical controls fixed to isolate spatial structure.
    bake(p, seed) = botanical_textures(bark_material(; pattern=p, seed); resolution=128)
    textures = map(p -> bake(p, 8), bark_presets())
    for attr in (:albedo, :normal, :roughness)
        @test allunique(getproperty.(textures, attr))
    end
    for (name, maps) in zip(bark_presets(), textures)
        @test maps == bake(name, 8)
        @test maps.albedo != bake(name, 9).albedo
        @test all(map -> !allequal(map), maps)
        m = bark_material(name; seed=8)
        @test m == bark_material(String(name); seed=8)
        @test m.kind == :bark
        # Compare actual UVs on both sides of the seam. Opposite texel
        # centres lie half a pixel away from it and need not be identical.
        for u in (0f0, 0.25f0), v in (0f0, 0.125f0, 0.5f0, 0.875f0, 1f0)
            a = PlantGeom._surface(m, u, v)
            b = PlantGeom._surface(m, u + 1f0, v)
            @test all(isapprox(x, y; atol=2f-5) for (x, y) in zip(a, b))
        end
    end
    # Horizontal lenticels change more along v. Deep vertical furrows
    # change more around the circumference.
    function variation(name)
        image = botanical_textures(bark_material(name); resolution=256).albedo
        red = map(c -> Float32(c.r), image)
        return sum(abs, diff(red; dims=1)), sum(abs, diff(red; dims=2))
    end
    dv, du = variation(:birch)
    @test dv > du
    dv, du = variation(:oak)
    @test du > dv
end

end
