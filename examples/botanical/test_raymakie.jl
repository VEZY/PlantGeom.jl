# Optional image smoke test in the environment created by setup_botanical.
using Test
include("surfaces.jl")

function ray_faces_check()
    front = BotanicalScan(; albedo=fill(RGB(0.82, 0.02, 0.02), 2, 2))
    back = BotanicalScan(; albedo=fill(RGB(0.02, 0.02, 0.82), 2, 2))
    mat = leaf_material(; scan=front, back_scan=back, translucency=0, relief=0)
    pts = GB.Point3f[(-0.5, 0, -0.5), (0.5, 0, -0.5), (0.5, 0, 0.5), (-0.5, 0, 0.5)]
    mesh = GB.Mesh(pts, [GB.TriangleFace{Int}(1, 2, 3), GB.TriangleFace{Int}(1, 3, 4)])
    leaf = BotanicalMesh(1, mesh, mat; uv=[(0,0), (0,1), (1,1), (1,0)])
    RayMakie.activate!(visible=false)
    scene = Scene(; size=(100, 100), lights=[Makie.AmbientLight(RGBf(0.8, 0.8, 0.8))])
    cam3d!(scene; fov=36, center=false)
    plantviz!(scene, [leaf]; texture_resolution=64)
    function red_minus_blue(y)
        update_cam!(scene, Vec3f(0, y, 0), Vec3f(0), Vec3f(0, 0, 1))
        img = Makie.colorbuffer(scene; backend=RayMakie, samples=8, max_depth=3,
            rasterize=false, denoise=false, tonemap=:aces, gamma=2.2f0)
        return sum(c -> Float32(c.r) - Float32(c.b), img[31:70, 31:70]) / 1600
    end
    return (red_minus_blue(-2), red_minus_blue(2))
end

@testset "RayMakie botanical materials" begin
    front_score, back_score = ray_faces_check()
    @test front_score > 0.3
    @test back_score < -0.3
    parts = botanical_branch()
    scene = branch_scene(parts; size=(240, 180), resolution=128)
    groups = first(scene.plots).plots
    @test length(groups) == length(unique(p.material for p in parts))
    @test any(p -> p.material[] isa Hikari.Mix, groups)
    @test any(groups) do p
        m = p.material[]
        m isa Hikari.Principled && m.coat_weight > 0
    end
    image = Makie.colorbuffer(scene; backend=RayMakie, samples=8,
        max_depth=4, rasterize=false, denoise=false, tonemap=:aces, gamma=2.2f0)
    @test size(image) == (180, 240)
    @test count(c -> c.g > c.r + 0.1, image) > 2000
    @test count(c -> c.r > c.g + 0.2, image) > 400

    @testset "Hybrid response without external files" begin
        # Hold geometry, procedural pigment and illumination fixed. Only
        # the influence of a synthetic blue scan changes from left to right.
        blue = BotanicalScan(; albedo=fill(RGB(0.01, 0.03, 0.8), 4, 4))
        parts = BotanicalMesh[]
        for i in 1:3
            scan = BotanicalScan(blue; strength=(i - 1) / 2)
            skin = fruit_material(:coffee; scan)
            push!(parts, BotanicalMesh(i, _berry_sample(0.104 * (i - 2), 0), skin))
        end
        group = (; parts, width=0.33, aspect=3.0, depth=0.052)
        view = surface_scene(group; pixels=300, resolution=128)
        pixels = Makie.colorbuffer(view; backend=RayMakie, samples=8,
            max_depth=4, rasterize=false, denoise=false, tonemap=:aces, gamma=2.2f0)
        @test size(pixels) == (100, 300)
        channel(x) = sum(c -> Float32(c.r) - Float32(c.b), pixels[35:65, x-15:x+15])
        @test channel(50) > channel(150) > channel(250)
        @test channel(50) > 100 && channel(250) < -100
    end
end
