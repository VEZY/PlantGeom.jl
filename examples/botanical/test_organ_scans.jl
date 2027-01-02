# Optional integration test. First populate a cache with render_scans.
using Test
include("organ_scans.jl")

function test_organ_scans(cache)
    @testset "Offline leaf and fruit scans" begin
        mktempdir() do empty
            @test_throws ErrorException leaf_scan(empty; offline=true)
            @test_throws ErrorException fruit_scan(:apple, empty; offline=true)
            @test isempty(readdir(empty))
            file = joinpath(empty, "GreenLeaf07_1K_front_BaseColor.png")
            write(file, "changed")
            @test_throws ErrorException leaf_scan(empty; offline=true)
            @test read(file, String) == "changed"
        end
        @test_throws ArgumentError fruit_scan(:unknown, cache; offline=true)
        pair = leaf_scan(cache; offline=true)
        @test pair.scan.albedo != pair.back_scan.albedo
        @test pair.scan.reference == pair.back_scan.reference
        leaf(age, senescence=0) = leaf_material(; pair..., age, senescence, veins=0)
        maps(m, side) = botanical_textures(m; side, resolution=256)
        front, back = maps(leaf(1), :front), maps(leaf(1), :back)
        @test all(k -> front[k] != back[k], keys(front))
        @test sum(c -> Float64(c.g), back.albedo) > sum(c -> Float64(c.g), front.albedo)
        for side in (:front, :back)
            stages = [maps(m, side) for m in (leaf(0), leaf(1), leaf(1, 0.56))]
            @test allunique(getproperty.(stages, :albedo))
            @test allequal(getproperty.(stages, :normal))
        end
        for p in (:apple, :mango)
            skin = fruit_scan(p, cache; offline=true)
            @test size(skin.albedo) == size(skin.normal) == size(skin.roughness) == (512, 1024)
            @test all(n -> isapprox(dot(n, n), 1f0; atol=1f-5), skin.normal)
            @test all(n -> n[3] > 0, skin.normal)
            stages = [maps(fruit_material(p; scan=skin, ripeness=t), :front) for t in (0, 0.5, 1)]
            @test allunique(getproperty.(stages, :albedo))
            @test allequal(getproperty.(stages, :normal))
            @test allequal(getproperty.(stages, :roughness))
        end
    end
end
