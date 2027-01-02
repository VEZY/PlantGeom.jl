using PlantGeom
import GeometryBasics as GB

"""
    fruit_gallery()

Compare all fruit presets on the same berry mesh. In front view, each row
follows one preset from unripe to ripe. The display diameter is 35 mm.

```julia
write_glb("fruits.glb", fruit_gallery(); resolution=256)
```
"""
function fruit_gallery()
    mesh = reference_mesh(:berry).mesh
    points = GB.Point3f.(mesh.position)
    lo = reduce((a, b) -> min.(a, b), points)
    hi = reduce((a, b) -> max.(a, b), points)
    center = (lo + hi) / 2
    scale = 0.035f0 / maximum(hi - lo)
    parts = BotanicalMesh[]
    presets = fruit_presets()
    for (i, preset) in enumerate(presets), (j, r) in enumerate(0:0.25:1)
        row = (length(presets) + 1) / 2 - i
        offset = GB.Vec3f((j - 3) * 0.043, 0, row * 0.043)
        vertices = map(points) do p
            x, y, z = (p - center) * scale
            GB.Point3f(-z, y, x) + offset
        end
        skin = fruit_material(preset; ripeness=r)
        push!(parts, BotanicalMesh(length(parts) + 1, GB.Mesh(vertices, mesh.faces), skin))
    end
    return parts
end
