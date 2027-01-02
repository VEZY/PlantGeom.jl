# Avoid collisions between organs

Start with one triangular mesh per organ, all in the same world coordinates
and units. Use [`mesh_contacts`](@ref) to inspect overlaps. To move an organ,
tell [`avoid_collisions!`](@ref) where it attaches. Fixed objects need only a
mesh. No growth model, plant graph or organ labels are required.

## Rotate an existing mesh

In this small example, a horizontal patch crosses a vertical support.
The attachment at `(-2, 3, 1)` is outside the patch, as it would be for a
leaf with a separate petiole. The support stays fixed.

```@example pivot_example
using PlantGeom
import GeometryBasics as GB

triangle(a, b, c) = GB.Mesh([GB.Point3f(a...), GB.Point3f(b...), GB.Point3f(c...)],
                            [GB.TriangleFace{Int}(1, 2, 3)])
patch = triangle((7, 2, 1), (9, 3, 1), (7, 4, 1))
support = triangle((8, 2.5, 0.8), (8, 3.5, 0.8), (8, 3, 1.2))
index = MeshContactIndex([patch, support])
pivot = OrganPivot((-2, 3, 1); axis=(0, 1, 0), limit_deg=8)
fit = avoid_collisions!(index, [pivot, nothing])
corrected_blade = index[1]
@assert fit.initial == [(1, 2)] && isempty(fit.remaining)
@assert fit.rotated == [1] && index[2] === support
fit.angles_deg
```

The position of each entry identifies the organ. Keep a parallel vector of
your own IDs when importing a scene. Read the resulting surfaces from the
index. The meshes in the source file or graph remain unchanged.

| Desired behaviour | What to provide for each slot |
| --- | --- |
| Detect surface intersections | A triangular mesh in the common reference frame. |
| Fixed obstacle | `nothing` in the pivot vector. |
| Free pivot | `OrganPivot(point)`. The solver derives two axes from the point and the mean vertex position. The default limit is 28°. |
| Hinge | `OrganPivot(point; axis=direction, limit_deg=20)`. Only the first rotation parameter varies. |
| Bend as well as rotate | An odd section width of at least three in `samples_per_section`. Use a vector with zero for rigid slots. |
| Bend only | Use `OrganPivot(point; limit_deg=0)` and supply the section width. |

Mobile meshes must contain positions and triangles only. For local bending,
order vertices from base to tip in complete transverse rows. Each row runs
from one margin through the midrib to the opposite margin. An arbitrary
triangulation can rotate rigidly but may need remeshing to bend. If you have
a textured model, work with a position-only copy and use the unchanged
connectivity to update your original asset.

For a separate petiole, apply `fit.transforms[i]` to its points to follow
the rigid rotation. When the blade bends, update an attached midrib from
the middle point of each new row. The solver does not infer attachment
relationships. Exclude intended junctions from collision checks or group
parts that should move as one body.

## Protect a volume during the search

Surface intersections alone can miss a piece of blade entirely inside a
fruit. Fit an enclosing [`ContactSphere`](@ref) around each fruit and include
any safety margin in its radius. Keep those fruits out of the working
index. All slots, even fixed ones, are checked against all spheres, so a
fruit in both collections would touch its own sphere.

```@example pivot_example
fruit = ContactSphere((8, 3, 1), 0.25)
single = MeshContactIndex([patch])
safe = avoid_collisions!(single, [pivot]; protected=[fruit])
@assert isempty(safe.obstructed)
has_mesh_contact(single[1], [fruit])
```

A priority pass first reduces penetration into the protected volumes. A
surface pair may appear at this stage. Subsequent pivots and bends must
clear the volumes and remove surface pairs without creating new ones. To
veto new intersections with another set of surfaces, pass
`admissible=(i, trial) -> !has_mesh_contact(obstacles, trial)` with a
separate `MeshContactIndex`. This predicate checks proposed changes only.

Inspect `fit.remaining` and `fit.obstructed` for unresolved surface pairs and
organ indices touching a protected volume. Tangency counts. The search
samples discrete orientations and can leave contacts near an attachment
or in a dense cluster. It does not check the continuous motion between poses.

A growth model can instead supply `pose(i, angles)` to regenerate the organ,
its angular history, and a stiffness function. For example, AMAPSim updates
petioles and veins after the solve and carries state between observations.
A static import needs none of that history.

## Inspect an imported coffee tree

The same solver works on independent meshes. This Rubi export contains
2,618 leaf blades and 603 fixed cherries in metres. Only the blade meshes
enter the working index. Each pivot is the insertion of the petiole, with
a 28° limit. The blades have nine vertices per row. The same relative
stiffness `(1 - 11s/12)^4` decreases towards the tip of every blade.

On the original unadjusted export, blade pairs dropped from **1,324 to 13**
and blade–cherry pairs from **148 to 0**. We used one enclosing sphere per
cherry plus 0.2 mm and a separate index to reject trials that intersect
the actual cherry surfaces. Seventeen blades still touched or entered a
sphere. The requested clearance is stricter than surface separation.

```julia
# blades, insertions and cherries come from the import, in the same frame.
index = MeshContactIndex(blades)
obstacles = MeshContactIndex(cherries)
pivots = OrganPivot.(insertions)
fit = avoid_collisions!(index, pivots;
    protected=cherry_spheres,
    admissible=(_, trial) -> !has_mesh_contact(obstacles, trial),
    samples_per_section=9, stiffness=(_, s) -> (1 - 11s/12)^4)
```

## Trade movement against contacts

Start with the three leaves, select **Displacement**, then increase **Weight w**
from 0 to 100. Watch which leaf still moves. Select the whole tree to locate
the remaining contacts, or select a point on the chart to load its settings.

The viewer uses a second export of the **same Rubi tree**, with petioles and
pedicels already adjusted. All 324 runs start from those same 29 blade pairs
and 603 fixed cherries. Each slider position recalls a measured PlantGeom
result. The counters and chart cover all 2,618 leaves. The local panels count
only pairs between the displayed blades.

```@raw html
<iframe :src="'../mesh-contacts/pivots.html'" title="Explore the movement and remaining contacts of the Rubi coffee tree" loading="lazy" style="border:0;width:100%;height:800px"></iframe>
```

The whole-tree view simplifies each blade for display. The close-ups use all
171 vertices per blade. All metrics and contact tests use the full meshes.
Peak shift is the largest distance from any vertex to its original position.
RMS shift is the root mean square of those distances over **all** blade
vertices, including stationary ones.

Hold the pivot limit at 28°, bending at 60°, movement at 100% and edge
strain at 25%. A higher weight makes a large displacement more expensive.

| Movement weight | Blade pairs left | Leaves moved | Peak shift | RMS shift |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 14 | 19 | 56.07 mm | 1.66 mm |
| 10 | 17 | 11 | 39.37 mm | 0.88 mm |
| 100 | 23 | 7 | 8.45 mm | 0.19 mm |
| 1,000 | 27 | 2 | 2.14 mm | 0.03 mm |

All 324 runs left zero blade–cherry intersections. Each trial had to clear
the fruit surfaces. Setting both angles to zero leaves the original 29
pairs. With weight zero and the other sliders at their maximum, rotation
alone leaves 18 pairs and bending alone leaves 16.

### Choose hard limits and a preference

A hard limit rules out a pose. The weight ranks the allowed poses. For
example, with a weight of 100, moving a single leaf by 10% of its midrib
length costs the equivalent of one contact pair. A correction that clears
just that pair must move the leaf less to improve the score.

| Control | Julia setting | Meaning |
| --- | --- | --- |
| Pivot | `OrganPivot(point; limit_deg=28)` | Maximum rigid rotation in degrees, set separately for each organ. |
| Bending | `max_angle=deg2rad(60)` | Maximum amplitude in radians for a local bend, curl or twist. |
| Shift cap | `max_displacement=0.15` | No vertex may travel farther than 15% of the blade's midrib length from its input position, including the pivot and bend together. |
| Edge strain | `max_strain=0.05` | During bending each triangle edge may shorten or lengthen by at most 5%. |
| Weight w | `movement_weight=100` | Cost in pairs per unit of squared relative displacement, shared by the scene. |

The default displacement cap is infinite. The viewer's highest setting is
100%, which allows every accepted correction in the reference run. For a
rigid mesh without a section width, the reference length is the diagonal of
its initial axis-aligned bounding box. Keep vertices in corresponding order
if you supply a custom pose.

The following call reproduces the third row using the second export. Here
`obstacles` contains the fixed cherry surfaces. The initial volume protection
pass used on the raw export is unnecessary because the fruit surfaces are
already clear.

```julia
index = MeshContactIndex(blades)
obstacles = MeshContactIndex(cherries)
pivots = [OrganPivot(p; limit_deg=28) for p in insertions]
fit = avoid_collisions!(index, pivots;
    samples_per_section=9, stiffness=(_, s) -> (1 - 11s/12)^4,
    max_angle=deg2rad(60), max_displacement=1.0, max_strain=0.25,
    movement_weight=100,
    admissible=(_, trial) -> !has_mesh_contact(obstacles, trial))
length(fit.remaining), length(fit.moved)
```

For each leaf, divide its largest vertex displacement by its reference length
to obtain `dᵢ`. The surface search compares the number of remaining pairs
plus `movement_weight * sum(dᵢ²)`. It accepts a correction only if it removes
at least one pair, creates none and reduces this score. The initial priority
pass for protected volumes can override the weight while respecting the
displacement cap. The search samples a finite set of poses. A wider angle
range may lead to a different sequence of local decisions and more contacts.

## Explore tip stiffness and bending limits

Which leaf gives way when one tip meets another blade? Switch between
**Flexible tip** and **Stiffer tip**, then try **Profile** and **Displacement**.
Try the five stiffness ratios and seven bend limits. At a fixed angle limit,
only the stiffness of the upright leaf changes. At zero degrees neither
leaf can bend. The red line marks the original intersection.

```@raw html
<iframe :src="'../mesh-contacts/index.html'" title="Compare free leaf blades with two tip stiffness profiles" loading="lazy" style="border:0;width:100%;height:640px"></iframe>
```

## Let the two leaves share the bend

Build two separate blades in centimetres. The second leaf starts at 82 degrees
above the horizontal. Each row has four samples on each side of the midrib
and one on it, so `samples_per_section = 2 * across + 1`.

```@example leaf_contact
using PlantGeom

function blade(base, elevation, len, width, drop)
    builder = OrganMeshBuilder()
    add_lamina!(builder, base, 0.0, elevation, len, width;
                steps=24, across=4, drop)
    to_geometrybasics(builder)
end

upper = blade((0, 0, 2), 0.05, 11.0, 4.0, 0.42)
support = blade((6.3, 0, -4.6), deg2rad(82), 7.0, 3.0, 0.05)

function compare_tips(ratio)
    index = MeshContactIndex([upper, support])
    stiffness(i, s) = (i == 1 ? 1.0 : 0.75^4 * ratio^s) * (1 - 11s/12)^4
    fit = relax_laminae!(index; samples_per_section=9, stiffness)
    @assert fit.moved == [1, 2] && isempty(mesh_contacts(index))
    index
end

soft = compare_tips(0.1)
stiff = compare_tips(10.0)
mesh_contacts([upper, support]), mesh_contacts(soft), mesh_contacts(stiff)
```

The callback receives a blade index `i` and a material coordinate `s` from
zero at the base to one at the tip. Here the midrib radius scales with blade
width and tapers linearly to one twelfth of its basal value. We use its fourth
power as a relative bending stiffness. The factor `ratio^s` keeps the base
unchanged and makes the two examples differ by a factor of 100 at the tip.
These values illustrate sensitivity. They have not been fitted to coffee leaves.

```@example leaf_contact
using GeometryBasics: coordinates
using LinearAlgebra: norm

function displacement(index)
    map(1:2) do i
        original = (upper, support)[i]
        delta = coordinates(index[i]) .- coordinates(original)
        round(10 * maximum(norm, delta); digits=2)  # mm
    end
end
displacement(soft), displacement(stiff)
```

| Maximum displacement | Upper blade | Upright blade |
| --- | ---: | ---: |
| Flexible tip | 4.31 mm | 18.11 mm |
| Stiffer tip | 15.98 mm | 2.84 mm |

With the flexible tip, the first 14 sections of the upright blade stay
fixed. Check that the local change preserves its midrib length and area.

```@example leaf_contact
@assert coordinates(soft[2])[1:126] == coordinates(support)[1:126]
measure(m) = lamina_metrics(m; samples_per_section=9)
a, b = measure(support), measure(soft[2])
@assert a.midrib_length ≈ b.midrib_length
@assert isapprox(a.area, b.area; rtol=1e-9)
(a, b)
```

### Limit each leaf separately

Supply a number for the whole scene or a vector in mesh order for
`max_angle`, `max_strain` and `max_displacement`. Here the upper leaf can
move by up to 20% of its midrib length. The upright leaf must stay in place.
Both entry points accept these limits.

```@example leaf_contact
limited = MeshContactIndex([upper, support])
fit = relax_laminae!(limited; samples_per_section=9,
    max_angle=deg2rad.([60, 30]), max_strain=[0.25, 0.05],
    max_displacement=[0.20, 0.0], movement_weight=1)
@assert limited[2] === support
@assert maximum(norm, coordinates(limited[1]) .- coordinates(upper)) <=
        0.20 * measure(upper).midrib_length
fit.remaining, displacement(limited)
```

A zero movement cap fixes the entire organ. To allow rigid rotation while
keeping the blade shape unchanged, use a zero bend limit. To let the blade
bend around a fixed petiole, set its pivot limit to zero.

## Choose a response

Calling `mesh_contacts` only detects intersections. Call `relax_laminae!`
to replace selected meshes in an index. Without `stiffness`, the geometric
method favours small rotations over short mobile sections. It can also
hold any indexed object fixed with `fixed=[2]`.

Supplying `stiffness` enables a fourth shape, a terminal curl whose distal
tangent stays rotated. For each shape, the solver scores the change in
rotation from one midrib segment to the next. If `Δθ` is that change,
`ds` the mean length of the adjacent segments and `EI` their local relative
flexural rigidity, the bending contribution is `EI * Δθ² / (2ds)`. The
twist contribution uses `0.4EI`. These relative energies rank trial
shapes. They do not measure a force or establish a global energy minimum.

For growth sequences, pass `previous` as a vector containing each previous
blade's positions or `nothing` for new leaves. Match material rows and leaf
identities between observations. The model adds a penalty for changing the
previous bend or twist, with weight 0.2 relative to the stiffness term.
Rigid turns of an entire leaf leave the relative section angles unchanged.
The penalty can favour the same direction of bending at the next observation.
An incompatible vertex count disables that history for the blade.

## Choose the collision test

| Geometry | What to check |
| --- | --- |
| Two collections of triangle meshes | `mesh_contacts(left, right)` returns intersecting index pairs. |
| A canopy in one coordinate system | `mesh_contacts(index)` reports each pair once, including tangencies. |
| A replacement pose | `has_mesh_contact(index, trial; skip=i)` stops at the first other surface. |
| A pose with exactly one obstacle | `mesh_contacts(index, trial; skip=i, max_contacts=2)` returns one index if the obstacle is unique. |
| A mobile blade against a rigid object | Include the object's mesh in the index and mark its slot as fixed. |
| A fruit that must stay clear of a blade | Use `protected` for the volume and `admissible` for an extra surface check. |

Surface queries work on open sheets and closed meshes. A surface can lie
entirely inside a fruit without crossing its boundary. In the coffee example,
AMAPSim encloses each cherry in a sphere with 0.02 cm extra clearance. For
each candidate it computes the minimum distance from the centre to the blade
triangles, including their interiors. A vertex-only test could miss a cherry
passing through a wide triangle.

A second index can also keep a separate set of **surfaces** clear. The
callback runs during the initial search and the final angle refinement.

```@example leaf_contact
obstacles = MeshContactIndex([support])
candidates = MeshContactIndex([upper, support])
result = relax_laminae!(candidates; samples_per_section=9, fixed=[2],
    admissible=(i, trial) -> !has_mesh_contact(obstacles, trial))
result.moved
```

A pose query first compares the bounding boxes of entire organs. Within
overlapping meshes, a hierarchy of boxes groups neighbouring faces in
storage order. If two boxes are disjoint, the search skips all their
triangles. The remaining triangle pairs use the same intersection test.
Keeping nearby triangles together in the face array makes this filter more
effective. A limit on the contact count returns the first matching indices
in the usual order.

Replace a changed mesh with `index[i] = new_mesh` to refresh its bounding box
and invalidate its cached triangle boxes. In-place vertex edits would leave
the cache stale. Keep each index local to one sequential solve.

## How a blade bends

1. **Find neighbours.** A sweep over bounding boxes selects possible contacts.
   Triangle tests locate the first intersecting row on each blade. Only
   connected groups with contacts enter the search.
2. **Generate shapes.** Use a few windows along the midrib. A smooth pulse
   rotates successive midrib segments about the local transverse axis. A
   second, opposite pulse gives an arch. A twist rotates sections about the
   midrib instead. The first two rows, including the insertion direction,
   stay fixed. Angles are in radians and the default limit is 60 degrees.
3. **Keep the geometry usable.** Each midrib link keeps its length. A small
   rescaling across mobile rows restores one-sided area. Reject a width
   correction above 3%, edge changes above `max_strain` (25% by default) and intersections
   between triangles with disjoint vertex sets on the same blade.
4. **Choose a joint pose.** Reject new pairs and poses vetoed by the caller.
   Rank candidates by the contact and movement score, using the geometric
   or elastic cost to break ties. Larger groups retain up to twelve choices
   at each step. A group changes only if it loses at least one pair and
   improves the score.
5. **Reduce the bend.** Ten bisection steps move each selected angle towards
   zero, checking the surrounding blades and the extra constraints again.
   A tiny gap can remain because the contact test counts touching surfaces.

Only positions and triangle connectivity are needed. Supply a position-only
strip for each mobile blade and build tubes or normals from the final
positions. For mixed resolutions pass a vector of section sizes in index order.
The fit preserves total area. Individual triangles can still change area and
shape. The angular limits and edge checks are geometric safeguards, without
a calibrated stiffness, gravity load or contact force. Rebuild from the
unloaded geometry at each observation. The search checks poses at discrete
times and gives no guarantee along the path between them.

## Reconstruct the tree with AMAPSim

AMAPSim regenerates each trial blade from a profile. Its petioles and
pedicels can both rotate. These results start from the developed plant
(Rubi, seed 7101, stage 5.26) and use a fresh `CollisionAvoidance` for
each reconstruction. The elastic step keeps the fruit and petioles fixed.

| Response after the pivot sweeps | Blades changed locally | Blade pairs left | Blade–fruit pairs |
| --- | ---: | ---: | ---: |
| No local adjustment | 0 | 31 | 0 |
| Geometric | 9 | 24 | 0 |
| Elastic, including terminal curls | 16 | 19 | 0 |

These counts include the corrected projection onto triangle edges when
checking sphere clearance. The earlier coffee illustration used the
previous reconstruction with 29, 23 and 17 remaining blade pairs. Each
pair counts once, regardless of how many triangles meet.

The elastic mode changes both the shapes tested and their ranking. The
five additional separations therefore cannot be attributed to the energy
criterion alone.

For this reconstruction, the relative stiffness follows the fourth power of
the modelled midrib radius. A maturation factor rises from 0.5 to 1 over the
flush period. An application can supply its own stiffness function for
other species, hydration states or measurements.

Inspect `fit.remaining` for unresolved pairs, including crossings near the
insertion. To measure the additional cost, warm up Julia and time full
reconstructions of the same developed plant with and without contact
response. Use fresh contact state each time. Exclude growth and rendering.
