# Assemble a Scene

This page shows the recommended way to build a scene from:

- plants imported from files (`.opf` or `.gwa`)
- plants generated in Julia with the growth API
- optional ground geometry

TLDR: Use the [`make_scene`](@ref) function. It creates the scene root, places objects, relabels node ids, and returns a prepared
[`SceneGeometry`](@ref).

## Recommended API

```@example mixedscene
using PlantGeom
using MultiScaleTreeGraph
using CairoMakie

include(joinpath(pkgdir(PlantGeom), "docs", "src", "getting_started", "tree_demo_helpers.jl"))

files_dir = joinpath(pkgdir(PlantGeom), "test", "files")

imported = read_opf(joinpath(files_dir, "simple_plant.opf"))
generated = build_demo_tree_with_growth_api()

scene = make_scene(domain=(0.0, 0.0, 8.0, 4.0)) do sc
    add_plant!(
        sc,
        imported;
        group="imported",
        id=1,
        at=(1.0, 1.0, 0.0),
        rotation=0.25,
    )

    add_plant!(
        sc,
        generated;
        group="generated",
        id=2,
        at=(4.7, 1.4, 0.0),
        scale=1.15,
        rotation=-0.35,
        inclination_angle=0.12,
    )

    add_ground!(sc; nx=8, ny=4, group="ground", type="Ground")
end

f, ax, p = plantviz(scene.mtg, figure=(size=(920, 620),))
f
```

The `domain` is `(xmin, ymin, xmax, ymax)` in scene coordinates. It is also used
as the default ground extent when you call [`add_ground!`](@ref) inside the
builder block.

## Update a scene after growth

Each organ keeps its geometry on the MTG. [`prepare_scene`](@ref) writes the
placed vertices and triangles into a shared mesh. For example,
`scene.face2node[10]` identifies the organ that produced triangle 10.
You can still inspect an individual organ with `refmesh_to_mesh(leaf)`.

When only a few organs change, [`refresh_scene`](@ref) can reuse the geometry
of the others. Here we bend a bipinnate leaf by 30 degrees and compare the
position of its centre of area before and after bending.

```@example updatescene
using PlantGeom, MultiScaleTreeGraph

tree = MultiScaleTreeGraph.Node(NodeMTG(:/, :Plant, 1, 1))
leaf = emit_leaf!(tree; link=:/, length=0.25, width=0.1)
shapes = Dict(:Leaf => organ_prototype(:bipinnate))
rebuild_geometry!(tree, shapes; root_align=false)
before = prepare_scene(tree)

leaf[:LeafBend] = 30
rebuild_geometry!(tree, shapes; root_align=false)
bump_scene_version!(tree)
id = MultiScaleTreeGraph.node_id(leaf)
after = refresh_scene(before; changed_nodes=[id])

(scene_node(before, id).barycenter, scene_node(after, id).barycenter)
```

The two scenes have independent mesh arrays and share the same MTG.
Pass the **MTG node IDs** of all geometries edited in place, including every
organ that uses a modified reference mesh. PlantGeom detects additions,
removals and replacements automatically. If these are your only changes,
use `changed_nodes=Int[]`. If you do not know which organs changed, call
`prepare_scene` again. Recompute light interception after the geometry changes.

## Coordinate Units

PlantGeom keeps mesh coordinates and geometry summaries as plain numeric arrays
for predictable performance. A [`SceneUnits`](@ref) value records how those
numbers must be interpreted; it does not wrap every coordinate in a Unitful
quantity. Scenes use metres by default:

```julia
using Unitful

scene = make_scene(
    domain=(0.0, 0.0, 500.0, 300.0),
    units=SceneUnits(length=u"cm"),
) do sc
    # `at` and the domain are in centimetres. `read_opf` has already converted
    # this plant to metres, so declare that source unit explicitly.
    add_plant!(
        sc,
        read_opf("plant.opf"),
        group="plants",
        id=1,
        at=(100.0, 50.0, 0.0),
        geometry_length_unit=u"m",
    )
end

scene_length_unit(scene) # u"cm"
scene_area_unit(scene)   # u"cm^2"
```

`geometry_length_unit` belongs to each inserted object because one scene may
combine sources with different conventions. PlantGeom computes one conversion
factor before traversing that object, then applies transformations in this
order:

```text
scene placement ∘ unit conversion ∘ existing geometry transform
```

This means an existing geometry translation is converted with the object,
while `at`, `domain`, and ground coordinates are already in the scene unit. If
`geometry_length_unit` is omitted or equals the scene unit, PlantGeom adds no
conversion transform.

!!! note "Geometry created after insertion"

    Unit conversion is applied once to geometry that exists when
    `add_plant!` or `add_object!` runs. The source unit is not stored as a rule
    and is not replayed by `prepare_scene` or scene refreshes, because replaying
    it would rescale existing organs twice. Geometry emitted later must
    therefore be created directly in the scene unit.

The file readers have distinct boundaries:

- `read_opf` converts historical OPF centimetres to numeric metres by default.
  Add that result to a metre scene without `geometry_length_unit`, or declare
  `geometry_length_unit=u"m"` when the target scene uses another unit.
- `read_opf(...; coordinate_scale=1.0)` preserves OPF coordinate numbers. If
  those numbers represent centimetres, use `geometry_length_unit=u"cm"` when
  adding the object.
- `read_gwa` preserves the numeric coordinates stored in the GWA file. Declare
  their physical unit explicitly whenever it differs from the scene unit.
- `prepare_scene(mtg; units=...)` is metadata-only. It never guesses or rescales
  coordinates that are already assembled.

!!! warning "Units are not serialized in OPF or OPS"

    `SceneUnits` belongs to `SceneGeometry`; it is not written into the MTG,
    OPF, GWA, or OPS formats. The default `write_opf` convention treats numeric
    PlantGeom coordinates as metres and writes OPF centimetres. `write_ops`
    likewise has no scene-unit field. Normalize a non-metre scene to metres
    before an OPS round trip. For a standalone OPF written from another numeric
    convention, choose `coordinate_scale` explicitly and retain that convention
    outside the file.

## Add Objects

Use [`add_plant!`](@ref) for plant-like MTGs and [`add_object!`](@ref) for
standalone objects (like solar panels, or buildings).

```julia
oak = read_opf("plants/oak.opf"; mtg_type=NodeMTG)
bench = read_gwa("objects/bench.gwa"; mtg_type=NodeMTG)

scene = make_scene(domain=(0.0, 0.0, 10.0, 6.0)) do sc
    add_plant!(
        sc,
        oak;
        group="trees",
        id=1,
        at=(2.0, 2.0, 0.0),
        rotate=(z=20.0,),
        deg=true,
    )

    add_object!(
        sc,
        bench;
        group="furniture",
        id=10,
        type="Bench",
        at=(6.0, 1.5, 0.0),
        scale=0.8,
    )
end
```

Passing an OPF path or the result of `read_opf` works with the default scene.
The builder copies an imported tree into the scene's encoding and leaves the
original tree unchanged. Choose `MutableNodeMTG` if you want to edit the
encoding of the assembled nodes in place.

```julia
oak = read_opf("plants/oak.opf"; mtg_type=MutableNodeMTG)

scene = make_scene(domain=(0.0, 0.0, 10.0, 6.0); mtg_type=MutableNodeMTG) do sc
    add_plant!(sc, oak; group="trees", id=1)
end
```

Placement (*e.g.* `add_plant!`) can use the simple transform API:

- `at=(x, y, z)`
- `scale=s` or `scale=(sx, sy, sz)`
- `rotate=(x=..., y=..., z=...)`
- `deg=true` when rotation angles are in degrees

It can also use OPS-style placement:

- `rotation=...`
- `inclination_azimut=...`
- `inclination_angle=...`

Do not mix `rotate=` with OPS-style `rotation=` / `inclination_*=` placement in
the same object call.

## Reusing the Same Object More Than Once

`add_plant!` and `add_object!` copy MTG inputs before attaching them, so the same
loaded object can be reused safely:

```julia
base_plant = read_opf("myplant.opf"; mtg_type=NodeMTG)

scene = make_scene(domain=(0.0, 0.0, 5.0, 3.0)) do sc
    add_plant!(sc, base_plant; group="plants", id=1, at=(0.0, 0.0, 0.0))
    add_plant!(sc, base_plant; group="plants", id=2, at=(2.0, 0.0, 0.0))
end
```

Each insertion receives its own source-instance namespace. Consequently, two
copies may keep the same object-local node ids without colliding in downstream
models.

## Trace Geometry Back to Botanical Organs

A scene contains several distinct kinds of identity:

- a scene MTG node id identifies the copied and possibly relabelled scene node;
- `source_topology_id` is optional provenance copied from the input topology;
- [`SourceOwnerKey`](@ref) identifies the botanical source object that owns a
  geometric component.

Use [`source_owner`](@ref) or [`source_owners`](@ref) when results calculated on
scene components must be assigned back to botanical organs:

```julia
for scene_node_id in scene_node_ids(scene)
    owner = source_owner(scene, scene_node_id)
    # Compile `owner` to the corresponding object in the downstream model.
end
```

The complete `SourceOwnerKey` is the identity. Its `source_instance_id`
distinguishes repeated insertions and independent input topologies, while its
`source_node_id` identifies the owner inside that source object. The key is
scene-local: do not persist either integer alone as a globally stable botanical
identifier, and do not infer ownership from mesh-face order.

By default, every geometry-bearing node owns its own component. Compound
organs can provide a resolver when they are inserted. For example, leaflet
meshes can be owned by their enclosing `Leaf`:

```julia
function nearest_leaf(node)
    current = node
    while MultiScaleTreeGraph.symbol(current) !== :Leaf
        MultiScaleTreeGraph.isroot(current) &&
            error("No Leaf ancestor found for scene geometry")
        current = MultiScaleTreeGraph.parent(current)
    end
    return current
end

scene = make_scene(domain=(0.0, 0.0, 5.0, 3.0)) do sc
    add_plant!(
        sc,
        compound_plant;
        group="plants",
        id=1,
        source_owner=nearest_leaf,
    )
end
```

Several scene nodes may then share one owner key. The mapping survives copying,
placement transforms, scene-node relabelling, and later scene preparation.
Calling `add_plant!` or `add_object!` again preserves an existing botanical
mapping by default while assigning the copy a fresh source-instance namespace;
passing a new `source_owner` resolver recomputes it explicitly.

`prepare_scene` records private `_scene_*` attributes on the scene MTG to retain
this information across refreshes and organogenesis. PlantGeom's OPF writer
omits these implementation attributes. Moving an already stamped node between
two source instances is deliberately rejected: such a move would change the
meaning of its owner key. Reassemble or reinsert the complete object when a new
source-instance identity is intended; reparenting within the same source
instance remains supported.

### Compile owners to PlantSimEngine objects

When PlantSimEngine is loaded, [`compile_source_owner_map`](@ref) turns the
scene-local owner keys into validated PlantSimEngine object identities. The
default is intentionally strict: the model must have been constructed from the
exact `scene.mtg`, not a copy with coincidentally equal numeric ids.

```julia
using PlantSimEngine

model = CompositeModel(scene.mtg; status=initial_status)
PlantSimEngine.Advanced.refresh_bindings!(model)

owner_map = compile_source_owner_map(scene, model)
leaf_id = owner_map[SourceOwnerKey(1, 42)]
```

The returned map is read-only. Its keys are sorted by
`(source_instance_id, source_node_id)`, and lookup is a cached dictionary
operation. Several scene components sharing one owner produce one map entry;
several distinct owner keys may also map to the same PlantSimEngine object when
that is the explicit model design.

An assembled radiative scene and a physiological model do not always own the
same MTG root. In that case, provide the exact registered source root for each
scene instance:

```julia
owner_map = compile_source_owner_map(
    scene,
    model;
    source_roots=Dict(
        1 => exact_first_plant_root,
        2 => exact_second_plant_root,
    ),
)
```

For a non-MTG ownership scheme, use `object_resolver=key -> object`. Its result
may be a registered `Object`, `Status`, exact MTG node, `ObjectId`, or raw id;
PlantSimEngine always validates it through `object_id`. `source_roots` and
`object_resolver` are mutually exclusive. In particular, never construct an
`ObjectId` directly from `key.source_node_id`: that integer is meaningful only
inside its source-instance namespace.

The compiled map records weak references to the exact scene MTG and model,
along with their scene and topology revisions. Reuse it while:

```julia
source_owner_map_iscurrent(owner_map, scene, model)
```

returns `true`. Geometry refreshes, organogenesis, removal, or reparenting make
the map stale. Refresh PlantSimEngine bindings after a lifecycle change, then
compile a new map at that lifecycle barrier. Lookup and freshness checks are
allocation-free on the steady-state path; neither performs an MTG traversal.

## Export to OPS

`make_scene` returns a [`SceneGeometry`](@ref). The MTG scene root is stored in
`scene.mtg`:

```julia
write_ops("mixed_scene.ops", scene.mtg)
```

This will:

- write the OPS scene table
- emit one object file per child of the scene root
- preserve the final placed geometry when you read the OPS back with [`read_ops`](@ref)

## Inspect Prepared Scene Geometry

The returned [`SceneGeometry`](@ref) also contains a merged mesh and per-node
geometry summaries:

```julia
scene.merged_mesh
scene_node_ids(scene)
node_areas(scene)
node_barycenters(scene)
```

This representation is useful when a downstream model needs one mesh plus a map
from faces back to MTG node ids.

## Advanced: Manual Scene Roots

A lower-level API is also available when you need explicit control over the
scene root or want to work directly with OPS placement metadata. In that case,
create a `:Scene` root yourself and attach objects with [`place_in_scene!`](@ref).

```julia
using PlantGeom
using MultiScaleTreeGraph
using GeometryBasics

scene = Node(NodeMTG(:/, :Scene, 1, 0))
scene.scene_dimensions = (
    Point{3,Float64}(0.0, 0.0, 0.0),
    Point{3,Float64}(8.0, 4.0, 0.0),
)

imported = read_opf("simple_plant.opf"; mtg_type=NodeMTG)

place_in_scene!(
    imported;
    scene=scene,
    scene_id=1,
    plant_id=1,
    functional_group="imported",
    at=(1.0, 1.0, 0.0),
    rotation=0.25,
)
```

For each object root, [`place_in_scene!`](@ref) writes scene metadata compatible
with OPS:

- `sceneID`
- `plantID`
- `functional_group`
- `pos`
- `scale`
- `rotation`
- `inclinationAzimut`
- `inclinationAngle`
- optionally `filePath`

And by default it also:

- computes the same placement transform used by [`read_ops`](@ref)
- applies it to all geometry nodes in the object subtree
- stores that transform as `scene_transformation`
- relabels node ids when attaching the object to a scene so independent trees do not collide

Two separate objects often both start at node id `1`, so relabeling matters when
you attach multiple roots under one scene.

## Choosing an MTG encoding

[`make_scene`](@ref) uses `NodeMTG` by default. Its builder converts between
`NodeMTG` and `MutableNodeMTG` as it copies plants and objects. A path is
read directly into the scene's encoding. When loading a file yourself,
passing a matching `mtg_type` skips the conversion.

The builder updates direct links between nodes in the copied subtree. If
you store nodes inside a collection such as `plant[:tips] = [leaf]`, use
the same `mtg_type` for the plant and the scene.

When attaching nodes directly with `addchild!` or [`place_in_scene!`](@ref),
the two trees still need matching encodings. These operations attach the
original nodes.

## When Not To Build A Scene

If you only want a single standalone plant/object, keep it as an object-local
MTG and write it directly with [`write_opf`](@ref) or [`write_gwa`](@ref).

Build a scene only when the object is meant to live inside a larger spatial
assembly.
