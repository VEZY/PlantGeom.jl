# Organ library

Choose a shape, turn it around and copy the Julia expression that produced it.
Try the cereal blade, then the broadleaf. Both start at the origin. Turn on
**XYZ axes** to see how they attach to a shoot.

```@raw html
<iframe :src="'../organ-library/index.html'" title="Interactive PlantGeom organ library" loading="lazy" style="border:0;width:100%;height:1020px"></iframe>
```

```@example fixed_drawing
using PlantGeom

flower = reference_mesh(:blossom)
[(d.name, d.modes) for d in mesh_catalogue(historical=false)]
```

For a fixed organ, place the drawing with `organ_prototype(:blossom)`. The
insertion point stays at the origin even if the surface is asymmetric. Use
`organ_prototype(:internode)` for a support with a circular section. PlantGeom
builds the tube from the node dimensions and basal diameter ratio.

## Choose how a leaf gets its shape

Suppose you know where a leaf joins its shoot. How much more do you need to
measure? Start with the simplest question your simulation has to answer.

| What do you know? | Choice | What changes between leaves? |
| --- | --- | --- |
| A drawing or a scan already looks right | Fixed | Size and insertion |
| You know how the blade curves with age or rank | Parametric | You prescribe the bend and twist |
| You know the unloaded shape, weight and stiffness | Mechanical | PlantGeom computes the additional bend under gravity |

A **reference mesh** is a snapshot you can plot or export. A **prototype**
is the rule PlantGeom uses to build geometry on each node of a multiscale
tree graph (MTG). A single prototype can serve many leaves.

Both examples below use built-in shapes and illustrative values. You can
run them without installing the historical collection.

## Give a cereal blade a measured shape

Measure length **along the midrib**, from the blade base to its tip, and
width across the widest section. Imagine a blade 50 cm long and 5 cm wide.
Its tip points 32° below the initial direction of the midrib. The blade
also twists through 18° around that midrib.

Enter the dimensions in metres. The grey blade gives us a flat reference.
The green blade has the same developed length and width.

```@example cereal_blade
using PlantGeom, CairoMakie
import GeometryBasics
CairoMakie.activate!()

flat = reference_mesh(:cereal; length=0.50, width=0.05)
curved = reference_mesh(:cereal; length=0.50, width=0.05, bend=32, twist=18)

a = GeometryBasics.coordinates(flat.mesh)
b = GeometryBasics.coordinates(curved.mesh)
@assert first(a) == first(b)
@assert last(b)[1] < last(a)[1]

fig = Figure(size=(760, 340))
ax = Axis3(fig[1, 1]; aspect=:data, azimuth=-1.2, elevation=0.45,
           xlabel="X (m)", zlabel="Z (m)",
           yticklabelsvisible=false, yticksvisible=false, ylabelvisible=false, ygridvisible=false)
mesh!(ax, flat.mesh; color=:silver)
mesh!(ax, curved.mesh; color=:seagreen)
scatter!(ax, [0.0], [0.0], [0.0]; color=:black, markersize=9)
fig
```

Look at the black point. Both blades start there, along local **+X**.
**Y** spans the blade and **+Z** points out of its upper face at the base.
Positive `bend` turns the midrib towards local −Z. Its projection on X
shortens as it bends. Try changing only `twist` and watch the margins
rotate while the tip stays in place.

### Keep the shape or change it with age

To keep this exact shape, use
`organ_prototype(curved; reference_length=0.50, reference_width=0.05)`.
Giving the measured length matters because the
default for a fixed drawing is the distance it spans along the local X axis.
For your own mesh, use `anchor`, `tangent` and `up` to identify the attachment
point, initial direction and upper side in the drawing's coordinates.

To change the shape during growth, use
`organ_prototype(:cereal; bend=32, twist=18)`. A node can then supply its
own `LeafBend` or `LeafTwist` in degrees. Set the insertion angle on the
node to turn the whole blade. Use `bend` to change the tip direction
relative to that insertion.

## Load a tree leaf under its own weight

Use `mesh_catalogue(mode=:mechanical)` to find blades that support a load.
Here we attach one 25 cm blade to a plant. We keep its base horizontal
with `root_align=false` so we can see the effect of gravity from the side.

The unloaded tip already bends down by 6°. The blade weighs 0.10 N per
metre of midrib and has a constant flexural rigidity of 0.002 N m².
We record the profile, then set the node's load to zero and rebuild the
same leaf to recover its unloaded shape.

```@example tree_blade
using PlantGeom, MultiScaleTreeGraph, CairoMakie
import GeometryBasics
CairoMakie.activate!()

plant = MultiScaleTreeGraph.Node(NodeMTG(:/, :Plant, 1, 1))
leaf = emit_leaf!(plant; link=:/, length=0.25, width=0.10)
blade = organ_prototype(:broadleaf; rest_bend=6, load=0.10, rigidity=0.002)
prototypes = Dict(:Leaf => blade)

rebuild_geometry!(plant, prototypes; root_align=false)
loaded = GeometryBasics.coordinates(refmesh_to_mesh(leaf))
leaf[:LeafLoad] = 0.0
rebuild_geometry!(plant, prototypes; root_align=false)
unloaded = GeometryBasics.coordinates(refmesh_to_mesh(leaf))

@assert first(loaded) == first(unloaded)
@assert last(loaded)[3] < last(unloaded)[3]

fig = Figure(size=(760, 320))
ax = Axis(fig[1, 1]; xlabel="Horizontal distance (cm)", ylabel="Height (mm)")
for (points, label, color) in ((unloaded, "Unloaded", :slategray),
                              (loaded, "Under its own weight", :seagreen))
    lines!(ax, [100 * p[1] for p in points], [1000 * p[3] for p in points];
           linewidth=3, color=color, label=label)
end
axislegend(ax; position=:lb)
fig
```

The two profiles share an insertion point and an initial direction.
Double `rigidity` and rerun the example. The extra drop should decrease.
Gravity points along **world −Z**, even when the branch rotates.
Tissue thickness and the height difference between base and tip are
independent in this surface model.

!!! warning "Count each bend once"
    Use `bend` when you know the final profile. Use `rest_bend` with
    `load` and `rigidity` to predict the effect of weight. PlantGeom
    rejects a prescribed final bend combined with a load. An old drawing
    or a scan taken on the plant may already include sag. Keep it fixed
    until you have a defensible estimate of its unloaded shape.

## Calibrate a blade for your species

1. **Separate petiole and blade.** Record their lengths and insertion
   directions separately. If the petiole carries most of the deflection,
   model it separately and attach the blade at its tip. A procedural tube
   from `organ_prototype(:internode)` can represent a straight support.
2. **Trace the midrib.** Record the tangent at its base and tip and several
   points between them. Measure rotation of the margins for twist. Compare
   the profile of an unloaded or supported sample with the hanging blade.
3. **Measure weight and stiffness independently.** Divide blade weight
   in newtons by developed length in metres to estimate the uniform
   line load. Estimate flexural rigidity (EI) with a bending test.
   Check the predicted tip drop at a different orientation or load.

The model approximates the midrib as a cantilever with small additional
deflections. It computes bending moments on the unloaded shape and keeps
each segment length constant. Large deflections, wind-driven motion and
load-induced torsion require a different mechanical model.

Continue with [Growth API](../build_and_simulate_3d_plants/growth_api.md)
to add leaves at successive ranks, or [Prototype Mesh API](prototype_mesh_api.md)
to define your own geometry rule.

## Explore the AMAPsim collection locally

The public gallery contains the built-in drawings. The optional collection
uses the original SMB surfaces, which require separate access. It loads from
a local Julia artifact and never downloads files when you start PlantGeom.

If you have the matching archive, use a Julia session in the PlantGeom
documentation environment. Replace the path with your local archive.

```julia
using PlantGeom
root = pkgdir(PlantGeom)
include(joinpath(root, "dev", "install_drawings.jl"))
install_drawings("/path/to/AMAPSim-symbols.tar.gz")
mesh_catalogue(species="Wild cherry")
mesh_catalogue(group="Conifers", organ=:needle)
flower = reference_mesh("fleu101")
include(joinpath(root, "docs", "export_organ_library.jl"))
folder = mktempdir(; cleanup=false)
export_organ_library(folder; historical=true)
joinpath(folder, "index.html")
```

Open the returned file locally. Search by model or alias, or combine a
species with an organ. Open the full gallery to share a filtered view.
For example, append `?species=Wild+cherry` or `?group=Conifers&organ=needle`
to its URL. Each item lists the associated models. The viewer
fits each drawing to its own frame. OBJ export preserves the local coordinates
of the displayed representative. When dimensions matter, load an alias by
its exact name in Julia. Keep the archive and local preview private unless
you have permission to redistribute the drawings.

## Reading a historical drawing

The drawing name is an identifier. AMAPSim drawing tables assign identifiers to numbered symbols, and different models can reuse the same drawing. A symbol number only has meaning within its table. For example, `mod_Rauh #5` uses `fleu101`, a flower, while `merisier #5` uses `fleumeri`. The latter belongs to a series with `feumeri` (leaf) and `frumeri` (fruit). The `aigu101` needle appears in the `pinmar`, `pinoir` and `pinsyl` tables. A search for conifers will find it alongside needles without a confirmed species.

- **Linked** means a drawing name appears in a drawing table, model, example or asset list. Look at the evidence and the usage list to see which. Some examples reuse another species’ geometry. The same identifier can also refer to different revisions of a drawing.
- **Inferred** means the label is a working identification based on the historical name, related names or the shape. A group can be known even when the species is unclear.
- **Unknown** keeps the drawing discoverable when there is too little information to assign an organ.

Species and group filters are discovery aids. The species field may identify a cultivar group, genus or the plant in a model. An architectural model such as Rauh can apply to many taxa. Shape alone does not establish a mechanical model or measured parameters.

### Audit scope

The inventory covers 1,024 historical drawing names. The search examined 246 DTA files in AMAPSim and AMAPstudio, including repeated examples. It resolved drawing paths and texture suffixes and checked additional references in OPF data, model code and example assets. Links pool tables with the same base name. A model name without a symbol number may collect many symbols. The inventory excludes 67 props or geometric primitives and 49 axial segments or caps from the botanical gallery. These exclusions leave the original archive intact for C++ comparisons.

Of the remaining 908 names, 71 have usage evidence, 820 have inferred labels
and 17 have an unknown organ. Grouping by organ leaves 818 historical cards
and six built-in examples. The 90 aliases cover 84 identical surfaces, five
uniform scale changes and one rounding difference. Different orientations,
mirrored drawings and distinct needle outlines keep their own cards.

To verify the groups, run `python3 dev/check_aliases.py /path/to/smb/directory`
from the repository. The check compares oriented triangles in the original
attachment frame. For identical face indices it also compares coordinates
after dividing by a single scale, with a tolerance of 10⁻⁶. It never stretches
axes independently.
