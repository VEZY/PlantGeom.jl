module BotanicalFoliageTests

using Test, PlantGeom
using Colors: RGB

@testset "Leaf presets and original coffee appearance" begin
    @test leaf_presets() == (:coffee, :cacao, :maize, :maple, :oil_palm)
    @test leaf_material() == leaf_material("coffee") == leaf_material(:coffee; senescence=0)
    for (name, pattern) in zip(leaf_presets(), (:pinnate, :pinnate, :parallel, :palmate, :parallel))
        m = leaf_material(name)
        @test (m.kind, m.pattern) == (:leaf, pattern)
        @test m == leaf_material(String(name); venation=String(pattern))
        @test m.pigment != leaf_material(name; age=0).pigment
        @test leaf_material(name; waxiness=0.4).coat == 0.4f0
    end
    for age in (0f0, 0.17f0, 0.5f0, 1f0)
        m = leaf_material(; age)
        @test m.pigment == (1 - age) * Float32[0.135, 0.25, 0.023] +
            age * Float32[0.031, 0.126, 0.016]
        @test (m.veins, m.roughness, m.relief, m.translucency, m.coat) ==
            (10, 0.39f0, 0.65f0, 0.30f0, 0f0)
        for u in (0.01f0, 0.48f0, 0.8f0), v in (0.3f0, 0.5f0, 0.91f0)
            @test PlantGeom._foliage_surface(m, u, v, -0.3f0, 0.7f0) ==
                PlantGeom._blade(m, u, v, -0.3f0, 0.7f0)
        end
    end
    @test leaf_material(:maple; venation=:parallel).pattern == :parallel
    @test leaf_material(:maize; color=RGB(0, 1, 0)).pigment == Float32[0, 1, 0]
    @test_throws ArgumentError leaf_material(:unknown)
    @test_throws ArgumentError leaf_material(; veins=1.5)
    @test_throws ArgumentError leaf_material(; venation=:unknown)
    @test_throws ArgumentError leaf_material(; senescence=NaN)
    @test_throws ArgumentError leaf_material(; waxiness=-0.1)
end

@testset "Blade coordinates and senescence" begin
    # Sample the relief with no grain to isolate the location of major veins.
    z(m, u, v) = PlantGeom._foliage_surface(m, u, v, 0f0, 0f0)[2]
    maize = leaf_material(:maize; veins=8)
    maple = leaf_material(:maple)
    for u in (0.2f0, 0.4f0, 0.6f0), sign in (-1, 1)
        # A parallel strand follows a fixed fraction of local blade width.
        @test z(maize, u, 0.5f0 + sign * 3.5f0 / 16) > z(maize, u, 0.5f0 + sign / 4f0)
        # A lateral maple ray leaves the insertion at 30 degrees.
        v = 0.5f0 + sign * sqrt(u / (3 * (1 - u))) / 2
        @test z(maple, u, v) > z(maple, u, v - sign * 0.08f0)
    end
    bake(m) = botanical_textures(m; resolution=96)
    for name in leaf_presets()
        green = bake(leaf_material(name; seed=3))
        old = bake(leaf_material(name; seed=3, senescence=0.6))
        @test old == bake(leaf_material(name; seed=3, senescence=0.6))
        @test old.albedo != green.albedo
        @test old.normal == green.normal
        @test old.roughness != green.roughness
        @test green.normal != bake(leaf_material(name; seed=3, veins=0)).normal
        @test allequal(bake(leaf_material(name; relief=0)).normal)
        @test sum(c -> Float32(c.r), old.albedo) > sum(c -> Float32(c.r), green.albedo)
    end
    # At equal pigment and grain, drying advances from the margins and tip.
    m = leaf_material(:coffee; senescence=0.5)
    delta(u, v) = PlantGeom._foliage_surface(m, u, v, 0f0, 0f0)[3]
    @test delta(0.9f0, 0.98f0) > delta(0.9f0, 0.5f0) > delta(0.1f0, 0.5f0)
end

end
