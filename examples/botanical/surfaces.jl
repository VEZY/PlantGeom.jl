# Use the optional RayMakie environment from setup.jl. Only the hybrid
# comparison needs an external scan. The other plates work offline.
include("render.jl")
include("bark_scan.jl")

function _blade_sample(x)
    # Identical curved blades make the three venation patterns comparable.
    blade = lamina_mesh(1, 1; n_long=72, n_half=22, width_power=0.72)
    points = map(blade.position) do p
        u, y = p
        curl = -0.015sinpi(u) + 0.022y^2 + 0.012y * (u - 0.5)
        GB.Point3f(x - 0.107y + 0.015 * (u - 0.5), curl, 0.183 * (u - 0.5))
    end
    return GB.Mesh(points, blade.faces)
end

function _berry_sample(x, z)
    # Identical test surfaces, independent of the shape of the actual fruit.
    theta = range(0.01, π - 0.01; length=65)
    path = [Vec3f(x, 0, z - 0.043cos(t)) for t in theta]
    return extrude_tube_mesh(path; n_sides=96, radius=1,
        radii=0.043 .* sin.(theta), cap_ends=true)
end

function surface_samples(plate; cache=nothing, offline=false)
    parts = BotanicalMesh[]
    add(mesh, mat) = push!(parts, BotanicalMesh(length(parts) + 1, mesh, mat))
    if plate === :leaves
        for (i, m) in enumerate((
            leaf_material(:coffee; seed=2),
            leaf_material(:maize; seed=2),
            leaf_material(:maple; seed=2),
            leaf_material(:maple; seed=2, senescence=0.54),
        ))
            x = (i - 2.5) * 0.122
            add(_blade_sample(x), m)
            stalk = extrude_tube_mesh([(x - 0.011, 0, -0.106), (x - 0.0075, 0, -0.091)];
                radius=0.00115, n_sides=12, cap_ends=true)
            add(stalk, bark_material(; color=RGB(0.39, 0.44, 0.13)))
        end
        return (; parts, width=0.51, aspect=2.2, depth=0.036)
    elseif plate === :fruits
        for (i, name) in enumerate(fruit_presets())
            row, col = divrem(i - 1, 4)
            add(_berry_sample((col - 1.5) * 0.105, (0.5 - row) * 0.102),
                fruit_material(name; seed=11))
        end
        return (; parts, width=0.431, aspect=1.95, depth=0.052)
    elseif plate === :bark || plate === :hybrid
        samples = if plate === :bark
            [bark_material(k; seed=3) for k in (:birch, :oak, :pine, :eucalyptus, :oil_palm)]
        else
            isnothing(cache) && error("Pass a directory for the Bark 014 cache")
            measured = bark_scan(cache; offline)
            mixed = BotanicalScan(measured; color_weight=0.45,
                normal_weight=0.75, roughness_weight=0.65)
            [bark_material(:pine; seed=3, scan) for scan in (nothing, mixed, measured)]
        end
        # Match the 1.2 m scan to one circumference and 1.2 m along the stem.
        n = length(samples)
        for (i, mat) in enumerate(samples)
            x = (i - (n + 1) / 2) * 0.45
            mesh = extrude_tube_mesh([(x, 0, -0.6), (x, 0, 0.6)];
                n_sides=160, radius=1.2 / (2π))
            add(mesh, mat)
        end
        return (; parts, width=0.46n, aspect=plate === :bark ? 2.6 : 1.85,
            depth=0.26, grazing=true)
    end
    throw(ArgumentError("Choose :leaves, :fruits, :bark or :hybrid"))
end

function surface_scene(group; pixels=1440, resolution=1024)
    RayMakie.activate!(visible=false)
    w = group.width
    target = Vec3f(0)
    size = (pixels, round(Int, pixels / group.aspect))
    # Grazing light picks out bark ridges. Use two broad panels for the
    # other plates to avoid sharp shadows from neighboring samples.
    grazing = get(group, :grazing, false)
    lights = grazing ? [
        Makie.AmbientLight(RGBf(0.44, 0.48, 0.54)),
        Makie.DirectionalLight(RGBf(1.7, 1.58, 1.4), normalize(Vec3f(1, 0.52, -0.74))),
        Makie.DirectionalLight(RGBf(0.43, 0.49, 0.55), normalize(Vec3f(-1, 0.3, -0.14))),
    ] : [Makie.AmbientLight(RGBf(0.36, 0.39, 0.45))]
    scene = Scene(; size, lights, backgroundcolor=RGBf(0.86, 0.84, 0.79))
    distance = 2.5w
    cam3d!(scene; fov=2atand(w / (2distance * group.aspect)), center=false)
    plantviz!(scene, group.parts; texture_resolution=resolution)
    # Matte backing catches the shadows. Lights and backing stay out of GLB.
    d = group.depth
    corners = GB.Point3f[(-2w, d, -2w), (2w, d, -2w), (2w, d, 2w), (-2w, d, 2w)]
    tris = [GB.TriangleFace{Int}(1, 2, 3), GB.TriangleFace{Int}(1, 3, 4)]
    Makie.mesh!(scene, GB.normal_mesh(corners, tris); color=RGBf(0.78, 0.77, 0.72))
    key = w * Vec3f(-0.49, -0.74, 0.83)
    if grazing
        softbox!(scene, target, key, 0.66w, 3.3)
    else
        softbox!(scene, target, key, 0.74w, 8.5)
        softbox!(scene, target, w * Vec3f(0.76, -0.51, 0.19), 0.56w, 3.2)
    end
    update_cam!(scene, Vec3f(0, -distance, 0), target, Vec3f(0, 0, 1))
    return scene
end

"""
    render_surfaces(directory; cache=nothing, samples=128, pixels=1440, resolution=1024)

Render comparable RayMakie plates and write a GLB of each group. Passing a
cache directory adds the ambientCG comparison and enables its first download.
"""
function render_surfaces(directory; cache=nothing, offline=false, samples=128,
    pixels=1440, resolution=1024, export_glb=true,
    plates=isnothing(cache) ? (:leaves, :fruits, :bark) : (:leaves, :fruits, :bark, :hybrid))
    mkpath(directory)
    for plate in plates
        group = surface_samples(plate; cache, offline)
        scene = surface_scene(group; pixels, resolution)
        image = Makie.colorbuffer(scene; backend=RayMakie, samples, max_depth=4,
            rasterize=false, denoise=false, max_component_value=12f0, tonemap=:aces, gamma=2.2f0)
        PNGFiles.save(joinpath(directory, "$plate.png"), image)
        if export_glb
            write_glb(joinpath(directory, "$plate.glb"), group.parts; resolution)
        end
    end
    return directory
end
