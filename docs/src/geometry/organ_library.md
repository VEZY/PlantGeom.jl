# Organ library

Choose a shape, turn it around and copy the Julia expression that produced it.
Try **Bipinnate leaf** and turn on **Skeleton**. Bend the main rachis and
watch all eight side branches (pinnae) follow it. Click a blue pinna and
change its bend. Only its seven leaflets follow. Pick one leaflet to twist
it independently. Turn on **Wind** and adjust the sliders while it sways.

```@raw html
<iframe :src="'../organ-library/index.html'" title="Interactive PlantGeom organ library" loading="lazy" style="border:0;width:100%;height:1120px"></iframe>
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

To combine your own stem, leaf, vein and fruits, follow the
[organ assembly example](procedural_geometry.md#Assemble-an-organ-from-measured-dimensions).
It also shows how to supply an outline measured along a midrib.

In the gallery, **Behavior** lists the choices supported by the selected
shape. **Copy Julia**, **Save OBJ** and **Save GLB** follow the current static pose.
**Wind** adds motion in a WebGL 2 vertex shader. The base stays attached
while the support sways and each leaflet flutters about its own attachment.
Wind strength is a visual control with no physical units. Turn it off to
inspect the geometry used for calculations and export.

## One blade or several leaflets?

Look at the tissue between the main veins. If it is continuous, keep the
lobes on a single blade. The `:lobed` example uses one midrib and a varying
width. If you can follow separate blades back to their own bases, record
each leaflet's insertion on the shared support.

In the **pinnate** example, three pairs of leaflets attach at intervals
along the rachis and one leaflet ends it. The **palmate** example places
all five leaflets at the tip of the petiole. Bending the support carries the
local coordinate frame at every attachment with it. Bending a single leaflet
then changes its shape relative to that frame. Its neighbours stay in place.

The **bipinnate** example adds an intermediate level. Each pinna has its
own secondary rachis with three pairs of leaflets and a terminal leaflet.
Try bending the third pinna down and following the seven leaflets it carries.

```@example compound_leaf
using PlantGeom

pinnate = reference_mesh(:pinnate; bend=18, twist=12,
    leaflet_bend=[20, 20, 55, 20, 20, 20, 20], leaflet_twist=8)
bipinnate = reference_mesh(:bipinnate; bend=18, twist=8,
    branch_bend=[20, 20, 55, 20, 20, 20, 20, 20], branch_twist=6,
    leaflet_bend=14, leaflet_twist=8)
palmate = reference_mesh(:palmate; bend=18, leaflet_bend=20)
lobed = reference_mesh(:lobed; bend=18, twist=12)
map(r -> r.name, (pinnate, bipinnate, palmate, lobed))
```

In these examples each pair starts on the local −Y side. Count from the
base towards the tip for a pinnate leaf and from the outside towards
the centre for a palmate leaf. The terminal or central leaflet comes last.
Angles in degrees can be shared across leaflets or supplied in that order.

### Map your own attachments

Measure the support and mark the position of each leaflet along it.
Here the support spans half the leaf length. Each `u` is a fraction of
that support's developed length. In the straight, untwisted frame, record
the vector from insertion to tip, including the petiolule. Express `dx`
as a fraction of leaf length and `dy` and `halfwidth` as fractions of
leaf width. Each record creates exactly one leaflet.

```@example compound_leaf
layout = [
    (u=0.32, dx=0.12, dy=-0.42, halfwidth=0.09),
    (u=0.58, dx=0.17, dy=0.45, halfwidth=0.10),
    (u=1.00, dx=0.50, dy=0.00, halfwidth=0.12),
]
prototype = organ_prototype(:pinnate; carrier=0.5, leaflets=layout,
    bend=20, leaflet_bend=[10, 25, 5], leaflet_twist=(12, -8, 0))
[p.name for p in available_parameters(prototype)]
```

### Add as many levels as you need

Replace `halfwidth` with `leaflets` to make an axis carry children of its
own. Measure each insertion fraction `u` along the **immediate parent**.
The offsets point along and across that parent's local frame at the
insertion. Their units remain fractions of the whole leaf's length and
width. The example below repeats one pattern on two branches. Each branch
can bend independently even though the two share a description.

```@example compound_leaf
tips = [
    (u=0.62, dx=0.05, dy=-0.08, halfwidth=0.025),
    (u=0.62, dx=0.05, dy= 0.08, halfwidth=0.025),
    (u=1.00, dx=0.10, dy= 0.00, halfwidth=0.030),
]
pair = [(u=0.8, dx=0.09, dy=side * 0.16, leaflets=tips) for side in (-1, 1)]
branches = [(u=0.7, dx=0.15, dy=side * 0.26, leaflets=pair) for side in (-1, 1)]
leaf = reference_mesh(:bipinnate; carrier=0.65, leaflets=branches,
    bend=20, branch_bend=[10, 15, 25, 30, 15, 25], leaflet_twist=12)
leaf.name
```

Angles are in degrees. A scalar applies to all axes of that kind.
For a vector, visit each branch and all its descendants before the next
sibling. Count supports and terminal blades separately. Here the first
three branch angles control the first support and its two children.
There are six supports and twelve terminal blades in all, in addition to
the main rachis. The structure can repeat at any depth.

Use the same keywords with `organ_prototype` for a whole `:Leaf` node
when the leaflets supply geometry. Keep separate nodes if you need
individual development or resource balances. The prototype shares the
skeleton and vertex attachments across instances. These examples prescribe
angles. They do not compute the weight each leaflet transmits to its support.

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
The gallery reports the vertical difference between their tips in millimetres.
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

## Explore the AMAPSim collection

The curated SMB drawings ship with PlantGeom. Julia reads a single drawing
on demand, with no separate installation. The gallery loads shapes in
small batches. Search by model or alias, or combine a species with an organ.

```@example fixed_drawing
cherry = mesh_catalogue(species="Wild cherry")
[entry.name for entry in cherry]
```

The drawings come from the **AMAPSim symbol library, AMAP (CIRAD)**,
under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
Keep the credit and licence with a shared drawing and describe any edits.
The OBJ header records the conversion and the expression for the exported
pose. The ten procedural examples and PlantGeom code use the MIT licence.

To save a stand-alone gallery, use the PlantGeom documentation environment.

```julia
using PlantGeom
root = pkgdir(PlantGeom)
mesh_catalogue(group="Conifers", organ=:needle)
flower = reference_mesh("fleu101")
include(joinpath(root, "docs", "export_organ_library.jl"))
folder = mktempdir(; cleanup=false)
export_organ_library(folder)
joinpath(folder, "index.html")
```

Open the returned file locally. Open the full gallery to share a filtered view.
For example, append `?species=Wild+cherry` or `?group=Conifers&organ=needle`
to its URL. Each item lists the associated models. The viewer
fits each drawing to its own frame. OBJ export preserves the local coordinates
of the displayed representative. When dimensions matter, load an alias by
its exact name in Julia.

## Draw or correct a skeleton

Search for `limbe_helianthus` in the gallery. This sunflower blade has
no guide. To see how a new midrib affects the blade, choose **Create
skeleton** and follow the centre of the blade from its base to its tip.

1. Click halfway along the blade, then at its tip. The first point stays
   at the drawing origin. Each click picks the visible surface. In a gap,
   the point keeps the depth of the previous station.
2. Drag the background to check the profile from the side. Drag a dot to
   move it, or enter its X, Y and Z coordinates. Click a line to insert a
   station. **Undo** and **Redo** also cover changes to the axes.
3. Choose **Test bend**. Check that the blade follows the line and that
   the base stays attached. Return to the drawing to adjust the trace.
4. Choose **Apply skeleton**. Try the bend and twist controls, then choose
   **Save JSON**. Put the file in your Julia working directory.

```julia
using PlantGeom

file = "limbe_helianthus.skeleton.json"
leaf = reference_mesh("limbe_helianthus"; skeleton=file, bend=25)
recipe = organ_prototype("limbe_helianthus"; skeleton=file, bend=25)
```

**Copy Julia** includes the file name for the current parametric pose.
The JSON stores the guide and the axis assigned to each vertex. Keep it
with your model. The angles belong to the Julia call. With all angles
zero, the vertices retain the drawing's original positions.

To correct an existing estimate, try **Edit skeleton** on `feujaca`.
Select a station on the main axis and move it. Both attached leaflets
follow. Use **Insertion** to move just one side axis to another station.
To add a leaflet, select its attachment on the main axis, choose **+ Side
axis** and click towards the leaflet tip. Each side axis attaches directly
to the main one. Use **Start over** to trace the entire drawing from scratch.

Moving points preserves the original vertex assignments on a compound
drawing. Adding or removing an axis, or choosing **Assign by distance**,
binds each vertex to its nearest segment. Inspect neighbouring leaflets
under bend, especially where their surfaces overlap.

!!! note "Where your edits live"
    **Apply skeleton** keeps a local copy for this drawing in the current
    browser when storage is available. The catalogue and shared links
    retain the original guides. Use **Load JSON** inside the editor to
    reopen a file on another device. **Use original** removes the local
    copy. Saved drawings support prescribed angles. Their unloaded shape
    and mechanical properties remain unknown.

### Choose a file for the next step

| Goal | Gallery action | What travels with the file |
| --- | --- | --- |
| Edit the guide later or use it in Julia | **Save JSON** after applying edits | Stations and vertex assignments for one named drawing |
| Pose the leaf in Blender or a 3D viewer | **Save GLB** | Mesh in the selected pose, material and any available skeleton with skinning weights |
| Analyse the current triangle surface | **Save OBJ** | Static mesh in the original coordinate frame |

Open a GLB in Blender, select the armature and enter **Pose Mode**.
Rotate the first joint of a side axis on `feujaca`. Its leaflet follows,
while the neighbouring leaflet keeps its pose. The gallery exports the
displayed static shape as the bind pose. A vertex follows up to two joints
along its axis, with weights determined by its position between stations.
The file contains no wind animation, preview links or mechanical solver.
Changing a joint in Blender uses the viewer's skinning algorithm. Use the
JSON guide in PlantGeom to reproduce the original bend and twist model.

GLB is the binary form of glTF 2.0. Export rotates PlantGeom coordinates
from Z up to Y up, mapping `(x, y, z)` to `(x, z, -y)`. One drawing unit
maps to one metre. Check the scale of historical drawings before using
them for measurement. A viewer may discard unused vertices or duplicate
faces on import.

### Read the PlantGeom JSON

The file identifies the format as `PlantGeom.skeleton`, version `1`. Its
`mesh`, `vertex_count` and `triangle_count` must match the source drawing.
Keep the same vertex order. All indices start at one.

- The first entry in `axes` has `id=1`, `role="main"` and null values for
  `parent` and `parent_station`. Its `points` start at the origin.
- Each following entry has a consecutive ID, `role="side"`, `parent=1`
  and a `parent_station` pointing to the insertion on the main axis.
  Its XYZ points start **after** the shared insertion. Moving the parent
  station therefore updates every attached blade.
- `vertex_axes` gives one axis ID per vertex in the drawing. PlantGeom
  computes the local offsets from the original mesh when loading the guide.

## Find the skeleton in an AMAPSim drawing

Select **Estimated compound** in the **Skeleton** filter and open
`feujaca`. Turn on **Skeleton** in the viewer. The white line follows the
rachis and the yellow lines run to the tips of the 24 side blades. Pick
one line and change **Axis bend**. The orange axis and its blade move
together. Adjust **Main bend** to move all twelve pairs. Turn on **Wind**
to see the same attachment pattern in motion.

Some drawings omit part of the rachis or leave a gap between the rachis
and each blade. In **Parametric** mode the shaded preview adds thin links
across these gaps. Switch to **Wireframe** to inspect the actual triangles.
The links move with the wind and stay out of the Julia mesh and OBJ file.

```@example fixed_drawing
compound = mesh_catalogue(skeleton=:compound)
blades = mesh_catalogue(skeleton=:blade)
(multiple_axes=length(compound), single_axis=length(blades))
```

In Julia, the 24 side angles follow the order shown in **Edit**. Here
only the third blade receives an extra 35° of bend.

```@example fixed_drawing
angles = zeros(24)
angles[3] = 35
leaf = reference_mesh("feujaca"; bend=18, leaflet_bend=angles, leaflet_twist=8)
recipe = organ_prototype("feujaca"; bend=18, leaflet_bend=angles, leaflet_twist=8)
leaf.name
```

Try `feaescu` for seven axes in a fan and `feutrif` for three blades.
Switch to **Estimated blade** to try coffee (`feucafe`) or a pea leaflet
(`folpisum`). Use `reference_mesh("feucafe"; bend=15, twist=8)` to
add curvature to the original drawing. The original points, triangles
and vertex order are available with `reference_mesh("feucafe")`.

### How the estimate works

PlantGeom considers drawings identified as leaves or leaflets. It skips
fragments, clusters and drawings of veins alone. Flowers can have the
same radial arrangement as a compound leaf, so geometry alone is not
enough to select candidates.

- **Multiple axes.** For the connectivity check, vertices at exactly the
  same position count as one. Triangles sharing an edge form patches.
  Separate blades may meet at a single point. The detector looks for a
  shared fan or paired bases along a carrier, sometimes with a terminal
  blade. It estimates each axis from its base, margins and tip. Original
  vertices keep their 3D offsets from the nearest segment on their axis.
- **Single axis.** The detector cuts the surface across the X direction
  at regular intervals. It checks the width on both sides, gaps and folds,
  then traces the height of the centre in the XZ plane. A separate narrow
  stalk is allowed. When the drawing omits the petiole, a narrow centred
  blade base within 40% of the projected length can supply the next
  station after the origin. Points extending slightly behind the insertion stay
  attached to the fixed base.
- **No guide.** If the evidence is ambiguous, keep the fixed drawing.
  Use **Create skeleton** to trace it yourself.

These are geometric estimates. A lobe modelled as a separate patch can
look like a leaflet. Check the overlay against your specimen before using
the angles in a simulation. The estimates cannot recover missing tissue,
unloaded curvature or stiffness. Wind is a visual effect.

Only the guide type is indexed for browsing. When you request a pose,
PlantGeom fits the axes to that drawing, including an alias at its own
scale. Reuse an `organ_prototype` to share those attachments across nodes.
After replacing source drawings, include `dev/index_drawing_guides.jl`
and run `write_drawing_guide_index()` in the package environment. A fresh
session reads the updated index. Tests re-run detection on the collection.

### Bend a drawing along a traced midrib

The gallery includes hand-traced midribs for `feulit2` and
`feumeri`. Switch from **Fixed** to **Parametric** to add bend and twist
to the existing relief. The six vertices of `feulit2` still form four
triangles, so the tip looks more angular than a finely sampled blade.

```julia
original = reference_mesh("feulit2")
posed = reference_mesh("feulit2"; bend=-5, twist=-22)
prototype = organ_prototype("feumeri"; bend=12, twist=8)
```

For your own `RefMesh`, supply a midrib polyline as `skeleton` to `organ_prototype` or
`reference_mesh`. Give the stations in the drawing's units from
`(0,0,0)` to the tip, in the XZ plane with strictly increasing X. Include
at least three stations for bending. Each vertex retains its lateral
offset and relief relative to the guide. A prototype shares these bindings
across instances and constructs deformed sections only when you request
the surface. Only pass `assume_unloaded=true` to enable a gravity load
if you have established that the reference is unloaded.

### Identify an organ

The drawing name is an identifier. AMAPSim drawing tables assign identifiers to numbered symbols, and different models can reuse the same drawing. A symbol number only has meaning within its table. For example, `mod_Rauh #5` uses `fleu101`, a flower, while `merisier #5` uses `fleumeri`. The latter belongs to a series with `feumeri` (leaf) and `frumeri` (fruit). The `aigu101` needle appears in the `pinmar`, `pinoir` and `pinsyl` tables. A search for conifers will find it alongside needles without a confirmed species.

- **Linked** means a drawing name appears in a drawing table, model, example or asset list. Look at the evidence and the usage list to see which. Some examples reuse another species’ geometry. The same identifier can also refer to different revisions of a drawing.
- **Inferred** means the label is a working identification based on the historical name, related names or the shape. A group can be known even when the species is unclear.
- **Unknown** keeps the drawing discoverable when there is too little information to assign an organ.

Species and group filters are discovery aids. The species field may identify a cultivar group, genus or the plant in a model. An architectural model such as Rauh can apply to many taxa. Shape alone does not establish a mechanical model or measured parameters.

### Audit scope

The inventory covers 1,024 historical drawing names. The search examined 246 DTA files in AMAPSim and AMAPstudio, including repeated examples. It resolved drawing paths and texture suffixes and checked additional references in OPF data, model code and example assets. Links pool tables with the same base name. A model name without a symbol number may collect many symbols. The inventory excludes 67 props or geometric primitives and 49 axial segments or caps from the botanical gallery. These exclusions leave the original archive intact for C++ comparisons.

Of the remaining 908 names, 71 have usage evidence, 820 have inferred labels
and 17 have an unknown organ. Grouping by organ leaves 818 historical cards
and ten built-in examples. The 90 aliases cover 84 identical surfaces, five
uniform scale changes and one rounding difference. Different orientations,
mirrored drawings and distinct needle outlines keep their own cards.

To verify the groups, run `python3 dev/check_aliases.py /path/to/smb/directory`
from the repository. The check compares oriented triangles in the original
attachment frame. For identical face indices it also compares coordinates
after dividing by a single scale, with a tolerance of 10⁻⁶. It never stretches
axes independently.

To compare the browser and Julia poses, include `dev/check_organ_poses.jl`
in the docs environment with Node on your path. Run `check_organ_poses()`
to include the inferred and traced drawings or `check_organ_poses(historical=false)`
to check the procedural examples alone.
