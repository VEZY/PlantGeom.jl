using Makie, RayMakie
import Hikari
import PNGFiles
include("branch.jl")

function softbox!(scene, target, center, width, power)
    aim = normalize(target - center)
    u = normalize(cross(aim, Vec3f(0, 0, 1))) * (width / 2)
    v = cross(aim, u)
    points = GB.Point3f[center - u - v, center + u - v, center + u + v, center - u + v]
    panel = GB.normal_mesh(points, [GB.TriangleFace{Int}(1, 2, 3), GB.TriangleFace{Int}(1, 3, 4)])
    lamp = Hikari.Emission(color=(1, 0.96, 0.86), strength=power, two_sided=true)
    return Makie.mesh!(scene, panel; material=lamp, ray_visibility=Hikari.Visibility(camera=false))
end

function branch_scene(parts; size=(1080, 810), resolution=512)
    RayMakie.activate!(visible=false)
    lights = [
        Makie.AmbientLight(RGBf(0.52, 0.60, 0.68)),
        Makie.DirectionalLight(RGBf(2.4, 2.25, 1.94), Vec3f(0.4, 0.36, -0.52)),
        Makie.DirectionalLight(RGBf(1.7, 1.5, 1.18), Vec3f(-0.2, -0.25, -0.35)),
    ]
    scene = Scene(; size, lights, backgroundcolor=RGBf(0.74, 0.76, 0.73))
    cam3d!(scene; fov=2atand(0.75 * 18 / 59), center=false)
    plantviz!(scene, parts; texture_resolution=resolution)
    softbox!(scene, Vec3f(0), Vec3f(-0.27, -0.37, 0.35), 0.42, 2.4)
    update_cam!(scene, Vec3f(0, -0.565, 0.135), Vec3f(0, 0, 0.01), Vec3f(0, 0, 1))
    return scene
end

function render_branch(directory; samples=64)
    parts = botanical_branch()
    write_glb(joinpath(directory, "branch.glb"), parts)
    scene = branch_scene(parts)
    image = Makie.colorbuffer(scene; backend=RayMakie, samples, max_depth=4,
        rasterize=false, denoise=false, max_component_value=12f0, tonemap=:aces, gamma=2.2f0)
    PNGFiles.save(joinpath(directory, "branch.png"), image)
    return scene
end
