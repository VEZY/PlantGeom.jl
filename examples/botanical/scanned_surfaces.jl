# Synthetic meshes in metres. Only surface detail comes from external sources.
include("surfaces.jl")
include("organ_scans.jl")

function _scan_blade(x, back)
    template = lamina_mesh(1, 1; n_long=128, n_half=36, width_power=0.82)
    sign = back ? -1 : 1
    # Rotate the same blade half a turn around its long axis for the reverse
    # view. Winding, normals and UVs follow the organ, as they do on a plant.
    points = map(template.position) do p
        u, y = p
        width = 0.110 * (1.03 - 0.20u) * (1 + 0.022sin(18u + y))
        across = width * y - 0.006 * (u - 0.5)
        depth = -0.010sinpi(u) + 0.024y^2 + 0.009y * (u - 0.5)
        GB.Point3f(x - sign * across, sign * depth, 0.162 * (u - 0.46))
    end
    return GB.Mesh(points, template.faces)
end

function _leaf_stages(pair, back)
    parts = BotanicalMesh[]
    for (i, (age, senescence)) in enumerate(((0.0, 0.0), (1.0, 0.0), (1.0, 0.56)))
        x = (i - 2) * 0.122
        material = leaf_material(; pair..., age, senescence, veins=0, seed=3,
            roughness=0.42, translucency=0.16)
        push!(parts, BotanicalMesh(2i - 1, _scan_blade(x, back), material))
        x0 = x + (back ? 0.003 : -0.003)
        stalk = extrude_tube_mesh([(x0 - 0.001, 0, -0.091), (x0, 0, -0.074)];
            radii=[0.0009, 0.0014], radius=1, n_sides=12, cap_ends=true)
        push!(parts, BotanicalMesh(2i, stalk, bark_material(; color=RGB(0.47, 0.35, 0.19))))
    end
    return (; parts, width=0.382, aspect=1.84, depth=0.028)
end

function _leaf_detail(pair)
    material = leaf_material(; pair..., age=1, veins=0, seed=3,
        roughness=0.42, translucency=0.16)
    parts = [BotanicalMesh(i, _scan_blade(x, i == 2), material)
             for (i,x) in enumerate((-0.053, 0.053))]
    return (; parts, width=0.19, aspect=1.84, depth=0.028)
end

function _scan_fruit(x, z, apple)
    theta = range(0.007, π - 0.007; length=85)
    path, radii = Vec3f[], Float64[]
    for a in theta
        t = -cos(a)
        if apple
            # A shallow depression at each pole and broader shoulders.
            push!(path, Vec3f(x, 0, z + 0.040t * (1 - 0.18t^16)))
            push!(radii, 0.043sin(a)^0.85 * (1 + 0.105t))
        else
            push!(path, Vec3f(x, 0, z + 0.054t))
            push!(radii, 0.036sin(a) * (1 + 0.21t - 0.05t^2))
        end
    end
    mesh = extrude_tube_mesh(path; radii, n_sides=116, radius=1, cap_ends=true)
    apple && return mesh
    # Bend the fruit without changing the order of the rings.
    points = map(mesh.position) do p
        t = (p[3] - z) / 0.054
        GB.Point3f(p[1] + 0.009 * (t + t^2 - 0.55), p[2], p[3])
    end
    return GB.Mesh(points, mesh.faces)
end

function _fruit_stages(apple, mango)
    parts = BotanicalMesh[]
    for (i, ripeness) in enumerate((0.0, 0.5, 1.0))
        x = (i - 2) * 0.109
        skin = fruit_material(:apple; ripeness, scan=apple, seed=5)
        push!(parts, BotanicalMesh(3i - 2, _scan_fruit(x, 0.056, true), skin))
        stem = extrude_tube_mesh([(x, 0, 0.087), (x + 0.003, 0, 0.104)];
            radius=0.0016, n_sides=12, cap_ends=true)
        push!(parts, BotanicalMesh(3i - 1, stem, bark_material()))
        skin = fruit_material(:mango; ripeness, scan=mango, seed=5)
        push!(parts, BotanicalMesh(3i, _scan_fruit(x, -0.054, false), skin))
    end
    return (; parts, width=0.33, aspect=1.39, depth=0.052)
end

function _scan_render(directory, name, group; samples, pixels, resolution, export_glb)
    scene = surface_scene(group; pixels, resolution)
    img = Makie.colorbuffer(scene; backend=RayMakie, samples, max_depth=4,
        rasterize=false, denoise=false, max_component_value=12f0, tonemap=:aces, gamma=2.2f0)
    PNGFiles.save(joinpath(directory, "$name.png"), img)
    if export_glb && name in (:front, :fruits)
        file = name === :front ? "leaves.glb" : "fruits.glb"
        write_glb(joinpath(directory, file), group.parts; resolution)
    end
end

"""
    render_scans(directory; cache, offline=false, samples=128, pixels=1440,
                 resolution=1024, export_glb=true)

Render both sides of three leaves, a close-up and two fruit skins at
three stages. The first call downloads the verified CC0 assets into `cache`.
"""
function render_scans(directory; cache, offline=false, samples=128, pixels=1440,
    resolution=1024, export_glb=true)
    mkpath(directory)
    options = (; samples, pixels, resolution, export_glb)
    pair = leaf_scan(cache; offline, roughness_weight=0.57)
    for side in (:front, :back)
        group = _leaf_stages(pair, side === :back)
        _scan_render(directory, side, group; options...)
    end
    _scan_render(directory, :detail, _leaf_detail(pair); options...)
    apple = fruit_scan(:apple, cache; offline, color_weight=0.69)
    mango = fruit_scan(:mango, cache; offline, color_weight=0.9)
    _scan_render(directory, :fruits, _fruit_stages(apple, mango); options...)
    return directory
end
