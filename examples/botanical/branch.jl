using PlantGeom
import GeometryBasics as GB
using Colors: RGB
using LinearAlgebra: norm, normalize, cross

# A synthetic branch in metres. Only the relative positions matter here.
function botanical_branch()
    V = GB.Vec3f
    parts = BotanicalMesh[]
    function add(mesh, mat)
        push!(parts, BotanicalMesh(length(parts) + 1, mesh, mat))
    end
    shoot = bark_material(color=RGB(0.39, 0.48, 0.16), relief=0.25)
    function twig(a, b, r)
        add(extrude_tube_mesh([a, b]; radius=r, n_sides=12, cap_ends=true), shoot)
    end
    stem = [V(-0.048, 0.01, -0.084), V(-0.023, 0, -0.032),
        V(0, 0, 0), V(0.027, 0.006, 0.039), V(0.052, 0.014, 0.079)]
    add(extrude_tube_mesh(stem; n_sides=20, radius=1,
        radii=[0.0045, 0.004, 0.0036, 0.003, 0.002], cap_ends=true), bark_material())

    # Bend a regular lamina while keeping its intrinsic grid.
    function blade(origin, tip, breadth, age, roll, seed)
        axis = normalize(tip - origin)
        side = normalize(cross(V(0, -1, 0.35), axis))
        side = cos(roll) * side + sin(roll) * cross(axis, side)
        up = cross(axis, side)
        base = origin + 0.014f0 * axis
        twig(origin, base, 0.001)
        leaf = lamina_mesh(1, 1; n_long=48, n_half=10, width_power=0.78)
        pts = map(leaf.position) do p
            u, y = p
            depth = 0.016sinpi(u) + 0.018y^2 + 0.012y * (u - 0.5)
            lateral = breadth * y * (1 + 0.02sin(47u + y))
            GB.Point3f(base + u * (tip - base) + lateral * side + depth * up)
        end
        add(GB.Mesh(pts, leaf.faces), leaf_material(; age, seed))
    end
    blade(stem[2], V(-0.143, 0.006, -0.064), 0.051, 1.0, -0.2, 1)
    blade(stem[2], V(0.090, 0.005, -0.085), 0.051, 0.85, 0.2, 2)
    blade(stem[3], V(0.148, 0.008, -0.021), 0.060, 1.0, 0.18, 3)
    blade(stem[4], V(-0.112, 0.008, 0.063), 0.054, 0.7, -0.32, 4)
    blade(stem[4], V(0.134, 0.010, 0.069), 0.043, 0.18, 0.5, 5)
    blade(stem[5], V(-0.021, 0.024, 0.102), 0.030, 0.0, -0.05, 6)

    # A shallow depression at each pole gives the fruit its characteristic shoulders.
    function cherry(origin, center, radius, ripeness, seed)
        axis = normalize(center - origin)
        theta = range(0.01, π - 0.01; length=30)
        z = -cos.(theta)
        path = [center + axis * (radius * 1.13 * t * (1 - 0.065t^24)) for t in z]
        radii = [radius * sin(t) * (1 - 0.05cos(t)) for t in theta]
        twig(origin, first(path), 0.0007)
        mesh = extrude_tube_mesh(path; n_sides=36, radii, radius=1, cap_ends=true)
        add(mesh, fruit_material(:coffee; ripeness, seed))
    end
    cherry(stem[3], V(-0.028, -0.027, 0.006), 0.013, 0.96, 7)
    cherry(stem[3], V(-0.006, -0.043, -0.007), 0.014, 1.0, 8)
    cherry(stem[3], V(0.016, -0.033, 0.011), 0.012, 0.84, 9)
    cherry(stem[3], V(-0.012, -0.024, 0.026), 0.011, 0.3, 10)
    cherry(stem[4], V(0.013, -0.013, 0.052), 0.010, 0.0, 11)
    cherry(stem[4], V(0.036, -0.018, 0.034), 0.010, 0.12, 12)
    return parts
end
