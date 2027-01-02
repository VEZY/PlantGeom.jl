# Botanical materials and Blender

Give a mesh a leaf, fruit or bark surface without editing its geometry. Start
with one blade in metres. This example only needs PlantGeom.

```@example botanical
using PlantGeom

blade = lamina_mesh(0.13, 0.05)
young = leaf_material(age=0.15, veins=9, seed=2)
part = BotanicalMesh(17, blade, young)
write_glb("blade.glb", [part])
```

Open [the resulting blade](blade.glb) with **File → Import → glTF 2.0** in
Blender. Use Material Preview or Rendered mode. Select the leaf and check
**Object Properties → Custom Properties** for `plantgeom_id = 17`. The GLB
contains the images, so there is no texture folder to move.

## Compare leaf veins and bark

The same blade can carry a central vein with lateral ribs, lengthwise
bundles or a fan of veins. Compare those patterns by changing `venation`.
Changing the preset also selects a pigment, a number of veins and a surface
finish. The mesh still determines the outline.

```@example botanical
leaf_presets(), bark_presets()
```

```@example botanical
maize = leaf_material(:maize; senescence=0.4)
fan = leaf_material(:maple; venation=:palmate, veins=2)
glossy = leaf_material(:cacao; age=0.12, waxiness=0.25)
write_glb("fan.glb", [BotanicalMesh(20, blade, fan)])
```

Inspect the [fan of veins](fan.glb). Use `age` for expansion from young
to mature pigment and `senescence` for yellowing and drying. Both controls
range from 0 to 1. The oil palm preset represents a single leaflet.

On stems, choose `:birch` for horizontal lenticels, `:oak` for deep furrows,
`:pine` for plates, `:eucalyptus` for peeling patches or `:oil_palm` for
leaf scars on the stipe. The default `:generic` supplies fine longitudinal
grain. Use `pattern` to change the relief and markings independently of
the base pigment.

```@example botanical
stem = extrude_tube_mesh([(0, 0, 0), (0, 0, 0.3)]; radius=0.055, n_sides=64)
wood = bark_material(:pine; pattern=:oak, seed=3)
write_glb("stem.glb", [BotanicalMesh(21, stem, wood)])
```

The [stem](stem.glb) uses the pine pigment with oak furrows. Each preset
describes the outer surface. A cut end would need a separate material.

## Choose a fruit skin

Use the same mesh to compare a matte blueberry, a glossy coffee cherry and
a dimpled orange. The preset changes the pigment, roughness, relief and
clearcoat. It leaves the shape and size of the fruit alone.

```@example botanical
fruit_presets()
```

```@example botanical
berry = reference_mesh(:berry).mesh
skin = fruit_material(:blueberry; ripeness=0.8)
write_glb("berry.glb", [BotanicalMesh(18, berry, skin)])
```

Open [the blueberry](berry.glb) in Blender to inspect the skin. The table
below compares the albedo textures before lighting, from unripe to ripe.

```@setup botanical
import CairoMakie as CM
stages = 0:0.25:1
fig = CM.Figure(size=(760, 60 + 74length(fruit_presets())), fontsize=16)
CM.Label(fig[1, 1], "Ripeness", font=:bold, halign=:left)
for (j, r) in enumerate(stages)
    CM.Label(fig[1, j + 1], "$(Int(100r))%", tellwidth=false)
end
for (i, preset) in enumerate(fruit_presets())
    CM.Label(fig[i + 1, 1], string(preset), halign=:left, tellheight=false)
    for (j, r) in enumerate(stages)
        mat = fruit_material(preset; ripeness=r)
        pixels = botanical_textures(mat; resolution=128).albedo
        ax = CM.Axis(fig[i + 1, j + 1], yreversed=true)
        CM.hidedecorations!(ax)
        CM.hidespines!(ax)
        CM.image!(ax, permutedims(pixels))
    end
end
CM.rowgap!(fig.layout, 8)
CM.colgap!(fig.layout, 10)
CM.save("fruit-presets.png", fig; px_per_unit=2)
```

![Albedo maps for the fruit presets at five stages](fruit-presets.png)

The blueberry preset develops a waxy surface. The orange has pits, the
apple has fine spots and the cacao pod has longitudinal furrows. Ripening
also changes the freckles on a banana, the blush on a mango and the dark
tip of an oil palm fruit. Try `fruit_material(:apple; pattern=:mango)` to
keep the apple palette and use the mango markings.

To compare all the skins under the same lighting, open the
[3D gallery](fruits.glb) in Blender and switch to front view.

```@example botanical
include(pkgdir(PlantGeom, "examples", "botanical", "fruit_presets.jl"))
write_glb("fruits.glb", fruit_gallery(); resolution=256)
```

To match another variety, pass at least two colours in order of ripening.
PlantGeom spaces them evenly from 0 to 1 and mixes them in linear RGB. In
this example, the middle colour occurs at `ripeness=0.5`.

```@example botanical
using Colors
plum = [colorant"#658C32", colorant"#B5A347", colorant"#57366B"]
skin = fruit_material(; palette=plum, ripeness=0.8, roughness=0.5)
write_glb("plum.glb", [BotanicalMesh(19, berry, skin)])
```

The [plum example](plum.glb) uses the default coffee skin with a different
palette and roughness. To hold the pigment fixed, use `color` alone, for
example `fruit_material(:orange; color=colorant"gold")`. You can still adjust
`relief`, `coat` and `seed`. The presets are illustrative. For compatibility,
`cherry_material()` gives the same result as `fruit_material(:coffee)`.

## Render a branch with RayMakie

![RayMakie rendering of a synthetic branch with six leaves and fruit at different stages](botanical_branch.png)

The green and red fruit share a skin recipe. The youngest leaves use a lighter
pigment. The branch is synthetic and its dimensions are illustrative.

The example uses development revisions of Makie, RayMakie and Hikari. To keep
them separate from a modelling environment, start in this checkout and run
the following once with Julia 1.13 and `gzip` available.

```julia
using PlantGeom
demo = pkgdir(PlantGeom, "examples", "botanical")
include(joinpath(demo, "setup.jl"))
env = setup_botanical(mktempdir(; cleanup=false))
```

The script downloads four pinned source archives and creates a project in
`env`. Keep that directory while using the example. In a fresh Julia session
with that project active, run

```julia
using Pkg
Pkg.instantiate()
using PlantGeom
include(pkgdir(PlantGeom, "examples", "botanical", "render.jl"))
scene = render_branch(pwd(); samples=160)
```

This writes `branch.png` and `branch.glb`. The first image can take several
minutes while Julia compiles the renderer. The camera, area light and sky are
part of the demo scene. The GLB exports the organs alone. For a smaller test,
use `branch_scene(botanical_branch(); size=(360, 270), resolution=256)`.

If you already have the matching RayMakie environment, you can also place
parts in your own scene.

```julia
using Makie, RayMakie, PlantGeom
RayMakie.activate!(visible=false)
scene = Scene(size=(800, 600))
cam3d!(scene; center=false)
plantviz!(scene, [BotanicalMesh(17, lamina_mesh(0.13, 0.05), leaf_material())])
update_cam!(scene, Vec3f(0.065, -0.07, 0.15), Vec3f(0.065, 0, 0), Vec3f(0, 0, 1))
image = Makie.colorbuffer(scene; backend=RayMakie, samples=64, rasterize=false)
```

## Combine a scan and a procedural surface

![RayMakie comparison of procedural pine, a blend and the ambientCG Bark 014 scan on identical cylinders](botanical_hybrid.png)

From left to right, the three cylinders show procedural pine, a blend and
the [Bark 014 scan](https://ambientcg.com/view?id=Bark014) from ambientCG
([CC0](https://docs.ambientcg.com/license/)). The middle cylinder takes
45% of its colour, 75% of its normal map and 65% of its roughness from
the scan. This retains the warmer pine pigment while adding fine cracks.
The pine preset is an artistic choice. The scan's species is unknown.

Use the optional RayMakie project described above. In a fresh session,
render the comparisons with the following code.

```julia
using PlantGeom
include(pkgdir(PlantGeom, "examples", "botanical", "surfaces.jl"))
cache = joinpath(pwd(), "botanical-cache")
render_surfaces("plates"; cache)
```

This writes PNG and GLB files for leaves, fruits, bark and the comparison
above. The example maps the approximately 1.2 m square patch once around
a cylinder of circumference and height 1.2 m. To reproduce just the image
above, use `plates=(:hybrid,)`, `pixels=900`, `resolution=2048`,
`samples=224` and `export_glb=false` along with `cache`.

Passing `cache` downloads a 17 MB archive on first use and requires
`unzip`. The loader checks the archive and three PNG files with SHA-256.
Use `offline=true` to require existing, verified files. Omit `cache` to
render only the three procedural plates, without a network request.

```julia
scan = bark_scan(cache; offline=true)
mix = BotanicalScan(scan; color_weight=0.45, normal_weight=0.75, roughness_weight=0.65)
wood = bark_material(:pine; scan=mix, seed=3)
maps = botanical_textures(wood; resolution=1024)
```

Use a weight of zero for the procedural channel and one for the scan.
For example, set `color_weight=0` to preserve changes in pigmentation.
Missing channels always use the procedural surface. Making a new mix from
an existing scan reuses its image arrays.

You can supply your own images for any organ. The core accepts matrices
and requires no image decoder or network access. The following example
uses PNGFiles from the rendering environment.

```julia
import PNGFiles
detail = BotanicalScan(normal=PNGFiles.load("normal.png"), normal_format=:opengl,
    roughness=PNGFiles.load("roughness.png"), strength=0.65)
skin = fruit_material(:mango; ripeness=0.85, scan=detail)
leaf = leaf_material(:cacao; scan=detail)
```

Supply sRGB colour images and linear tangent normals or grayscale roughness
in the range 0–1. Use `normal_format=:directx` to reverse the green channel.
PlantGeom resamples each map in UV space, blends colours in linear RGB and
normalizes the mixed normals. For tileable images, `repeat=(2, 1)` repeats
the scan twice in u. Align the scan with the organ's UVs before use. Texture
coordinates restart on each mesh by default, so consecutive internodes
may have a visible seam. Both sides share the same maps unless you supply
a separate `back_scan`.

## Keep the skin as the organ develops

![RayMakie close-up showing the upper and lower surfaces of the same leaf](botanical_faces.png)

The small brown mark on the midrib is visible on both sides. The underside
on the right has a lighter pigment and more prominent veins. The example
uses the two sets of maps from [Green Leaf 07](https://www.cgbookcase.com/textures/green-leaf-07)
by cgbookcase. The author supplies the front and back without identifying
the species. The example fits each side to the blade using its opacity mask
and landmarks along its midrib. The mask only locates the edges of the scan.
The mesh determines the outline and area.

Start a fresh session in the optional RayMakie project described above.

```julia
using PlantGeom
include(pkgdir(PlantGeom, "examples", "botanical", "scanned_surfaces.jl"))
cache = joinpath(pwd(), "botanical-cache")
render_scans("scans"; cache)
```

Compare `front.png` and `back.png` from left to right. The first blade is
young, the second is mature and the last is senescent. Open `detail.png`
for a close-up. The two sides of each blade share one node in `leaves.glb`.

```julia
faces = leaf_scan(cache; offline=true, roughness_weight=0.57)
young = leaf_material(; faces..., age=0, veins=0)
mature = leaf_material(; faces..., age=1, veins=0)
old = leaf_material(; faces..., age=1, senescence=0.56, veins=0)
underside = botanical_textures(mature; side=:back)
```

The `faces` tuple supplies `scan` on the side pointed to by the mesh normals
and `back_scan` on the other side. Both images use the same positions along
the midrib and across the blade. Mirror a photograph of the underside if
needed to register it to the front. Set `veins=0` to leave the lateral veins
to the scan. PlantGeom keeps the procedural midrib.

![Two rows of RayMakie fruit skins at three stages of ripeness](botanical_skins.png)

The top row uses [3D Apple 002](https://ambientcg.com/view?id=3DApple002).
The lower row uses [3D Mango 001](https://ambientcg.com/view?id=3DMango001).
Both come from ambientCG photogrammetry. The example projects the colour,
normal and roughness maps from each original atlas onto a longitude and
latitude grid. The outermost intersection along a ray from the centre
supplies the skin. Deep recesses and overhangs can lose detail. The geometry
in `fruits.glb` comes from synthetic PlantGeom meshes.

```julia
apple = fruit_scan(:apple, cache; offline=true, color_weight=0.69)
stages = [fruit_material(:apple; scan=apple, ripeness=t) for t in (0, 0.5, 1)]
mango = fruit_scan(:mango, cache; offline=true, color_weight=0.9)
ripe = fruit_material(:mango; scan=mango, ripeness=1)
```

For your own maps, use `BotanicalScan(albedo=image, reference=:mean)`.
PlantGeom divides the scan by its mean in each linear RGB channel and
multiplies the result by the current procedural colour. With a single
reference colour for both leaf faces, a paler underside stays paler.
Use `reference=nothing` and `color_weight=1` to display the original albedo.
Each series illustrates pigment changes on a single acquisition. These
are synthetic developmental stages.

The three assets are CC0. The first run downloads roughly 57 MiB and
uses `unzip` for the fruit archives. The example checks the SHA-256 digests
in `examples/botanical/scan_checksums.toml`. Reuse the cache with
`render_scans("scans"; cache, offline=true)`. In a large plant, load each
scan once and reuse it across organs.

To check a populated cache without network access, run the following in a
fresh session of the same optional project, from the same directory.

```julia
using PlantGeom
include(pkgdir(PlantGeom, "examples", "botanical", "test_organ_scans.jl"))
test_organ_scans(joinpath(pwd(), "botanical-cache"))
```

## Style a plant by node

Use `plantviz(mtg; materials=:auto)` to choose materials from organ symbols.
`:Blueberry`, `:Orange`, `:Apple`, `:Banana`, `:Mango`, `:CacaoPod` and
`:OilPalmFruit` use the matching preset. `:Fruit`, `:Berry`,
`:Cherry` and `:CoffeeCherry` default to coffee.
For measurements stored in your own attributes, pass a function. Here the
attributes `age_fraction` and `ripeness` are already normalized to 0–1.

```julia
using MultiScaleTreeGraph
function appearance(node)
    symbol(node) == :Leaf && return leaf_material(age=node[:age_fraction])
    symbol(node) == :Fruit && return fruit_material(:orange; ripeness=node[:ripeness])
    return bark_material()
end

parts = botanical_meshes(mtg; materials=appearance)
plantviz(parts)
write_glb("plant.glb", parts)
```

The same function works directly in `plantviz(mtg; materials=appearance)` and
`write_glb("plant.glb", mtg; materials=appearance)`. Return `nothing` to skip
an organ. Normal MTG filters such as `symbol=:Leaf` work as well. Choose
`color` instead of `materials` to inspect a scientific variable with a colorbar.

A material snapshot stays fixed when the plant grows. Rebuild it after changing
the geometry or the attributes. Makie draws one mesh per distinct material,
while GLB keeps one object per input part. For thousands of organs, round the
age and ripeness into a few classes and reuse a small set of seeds. An
independent seed for every leaf would require thousands of texture sets.

## Inspect the maps

```@example botanical
maps = botanical_textures(young; resolution=512)
(size(maps.albedo), maps.roughness[1, 1].g)
```

| Control | Effect |
| --- | --- |
| `leaf_material(age=0.8, veins=9, translucency=0.3)` | A mature pigment, nine pairs of ribs and diffuse transmission through the blade |
| `fruit_material(:coffee; ripeness=0.9, coat=0.2)` | A red fruit with a shiny outer layer |
| `bark_material(roughness=0.7, relief=0.8)` | Longitudinal grain on a woody axis |
| `color`, `seed` | Override the base pigment with an sRGB colour or vary the repeatable mottling |
| `relief`, `roughness` | Strength of the normal map and baseline surface roughness |

The maps have half as many rows as columns. UV origin is at the upper left.
For a blade, u follows the midrib from base to tip and v crosses it from
margin to margin. Regular lamina grids, built-in blade drawings and tubular
rings are detected from connectivity. For other meshes the planar or radial
projection is approximate. Supply `uv=[(u1,v1), …]` per vertex for measured
coordinates, or `uv=(rows, columns)` for a regular row-major leaf grid.
An explicit UV argument takes priority over authored UVs.

## What survives the export

- PlantGeom keeps the original meshes and MTG attributes. The rendering copy
  uses Float32 vertices, triangulates polygons and splits texture seams. Relief
  changes shading only. The fruit keeps the silhouette of the supplied mesh.
- Use `meters_per_unit=0.01` for raw coordinates in centimetres. For a prepared
  scene, `write_glb("scene.glb", scene)` uses its units and the current MTG.
  It includes the source owner pair `source_instance_id` and `source_node_id`
  when available. Refresh the scene after edits to keep those keys current.
  PlantGeom converts Z-up to glTF Y-up. Blender converts it back at import.
- RayMakie uses a Hikari Principled surface with a tangent normal map, roughness
  map and clearcoat. A translucent lobe adds backlighting on leaves. Other
  Makie backends receive the front albedo and use their own shading. CairoMakie
  samples colours at vertices, so coarse meshes can lose fine veins. These
  visual parameters are unsuitable as calibrated reflectance or transmittance.
- RayMakie selects the side at each hit using the smooth shading normal.
  At grazing angles this can differ from the triangle normal. Diffuse
  transmission uses the average of both pigments. In glTF, a two-sided
  scan uses two single-sided primitives with opposite winding on the same
  node. They share positions and UVs. Enable backface culling in the viewer.
  Renderers that ignore it can show overlapping surfaces. Count each blade
  once in any area calculation on the exported model.
- glTF stores sRGB albedo, linear roughness and normal maps, zero metalness,
  and optional clearcoat and diffuse transmission extensions. Blender 4.1.1
  imported the clearcoat and maps but ignored diffuse transmission. The
  Hikari transmitted tint and Blender lighting also differ. OPF reduces a
  botanical material to one colour.
- The example was exercised on Metal with Julia 1.13.1, Makie 0.24.17,
  RayMakie 1.0.0-DEV and Hikari 0.1.0. Keep denoising disabled with these
  revisions. It masked parts of the branch in a test render. Other graphics
  devices have not been tested.

The test suite checks map reproducibility, channel blending, node selection,
UV coordinates, triangle winding, embedded image pixels and binary layout.
The synthetic branch, the four surface plates and the two scan scenes passed the Khronos
glTF validator without errors or warnings. Import checks in Blender 4.1.1
covered the branch (25 objects), the four plates (24 objects) and the scan
scenes (15 objects). Blender enabled backface culling on both leaf materials.
To test the shaders and the effect of scan weights in small RayMakie renders,
run the following in a fresh session with the optional project.

```julia
using PlantGeom
include(pkgdir(PlantGeom, "examples", "botanical", "test_raymakie.jl"))
```

See [3D plotting](makie_3d.md) for colouring by attribute and the
[organ library](../geometry/organ_library.md) for other meshes.
