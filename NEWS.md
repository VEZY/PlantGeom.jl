# Unreleased

- `bend_axis` now solves static equilibrium under the complete gravitational
  load on a forward planar path, including calls with `mode=:gravity`.
  This changes predicted shapes. Recheck calibrations or use the
  [compatibility settings](docs/src/geometry/axis_bending.md#reproducing-earlier-calculations)
  to reproduce earlier predictions. Use `axis_interval_volumes` to estimate
  axial mass from the same sections used for bending.

# PlantGeom 0.21.5

- Set the optional `target_area` keyword in `add_lamina!` to match a measured one-sided blade area in squared length units. The builder adjusts intermediate widths while preserving the midrib and nominal maximum width. This works with built-in and custom outlines when the requested area is attainable. Existing calls keep their original shape. [#197](https://github.com/VEZY/PlantGeom.jl/pull/197)

[Full changelog](https://github.com/VEZY/PlantGeom.jl/compare/v0.21.4...v0.21.5)

# PlantGeom 0.21.4

- Build compound organ meshes with `OrganMeshBuilder`, `add_tube!`, `add_ellipsoid!` and `add_lamina!`. Use `lamina_metrics` to measure midrib length and one-sided area over all or part of a blade. [#195](https://github.com/VEZY/PlantGeom.jl/pull/195)
- Compute bending and torsion along a loaded plant axis with `bend_axis`. Use the default `mode=:balanced` for bilateral loads or `mode=:vpalm` to reproduce the original VPalm calculation. [#193](https://github.com/VEZY/PlantGeom.jl/pull/193)
- Preview shadows with `plantviz(scene; ground=:auto)` on existing horizontal ground cells or a temporary floor. The preview leaves the simulation geometry unchanged. [#194](https://github.com/VEZY/PlantGeom.jl/pull/194)

[Full changelog](https://github.com/VEZY/PlantGeom.jl/compare/v0.21.3...v0.21.4)

# PlantGeom 0.21.3

- Assemble scenes faster by writing transformed vertices and triangles directly into the scene mesh. Individual organ meshes remain available through `refmesh_to_mesh`.
- Use [`refresh_scene(previous; changed_nodes=ids)`](https://github.com/VEZY/PlantGeom.jl/blob/v0.21.3/docs/src/build_and_simulate_3d_plants/scene_assembly.md#update-a-scene-after-growth) to reuse unchanged geometry in an MTG scene. PlantGeom detects added, removed and replaced geometries. For in-place edits, call `bump_scene_version!(mtg)` and pass the MTG node IDs of all affected organs, including those sharing an edited prototype. Recompute light interception after geometry changes.
- Convert sequential transformations to matrices faster while preserving the order of transformations.

[Full changelog](https://github.com/VEZY/PlantGeom.jl/compare/v0.21.2...v0.21.3)

# PlantGeom 0.21.2

- Use MultiScaleTreeGraph 0.17 or 0.16 with PlantGeom. When using the PlantSimEngine extension with MultiScaleTreeGraph 0.17, choose PlantSimEngine 0.16.

[Full changelog](https://github.com/VEZY/PlantGeom.jl/compare/v0.21.1...v0.21.2)

# PlantGeom 0.21.1

- Use the PlantSimEngine extension with either PlantSimEngine 0.15 or 0.16.
- Mix OPF and GWA paths, loaded plants and meshes in the same [scene builder](https://github.com/VEZY/PlantGeom.jl/blob/v0.21.1/docs/src/build_and_simulate_3d_plants/scene_assembly.md). The builder adapts `NodeMTG` and `MutableNodeMTG` trees to the scene and leaves the original plant attached to its source. Reading a path avoids an extra copy.
- Preserve the incoming edge when plotting a branch and honor an explicit `file_path` when exporting a scene to OPS.

[Full changelog](https://github.com/VEZY/PlantGeom.jl/compare/v0.21.0...v0.21.1)

# PlantGeom 0.21.0

## Organ library and interactive gallery

PlantGeom now ships 828 organ shapes. Use `mesh_catalogue` to find a shape, `reference_mesh` to inspect a pose and `organ_prototype` to reuse it across nodes.

```julia
using PlantGeom

mesh_catalogue(skeleton=:compound)
reference_mesh("feujaca"; bend=18, leaflet_bend=20, leaflet_twist=8)
organ_prototype(:cereal; length=0.50, width=0.05, bend=32, twist=18)
```

- [Browse the gallery](https://vezy.github.io/PlantGeom.jl/v0.21/organ-library/) or follow the [organ library tutorial](https://github.com/VEZY/PlantGeom.jl/blob/v0.21.0/docs/src/geometry/organ_library.md). The collection includes 10 procedural examples and 818 historical entries. All 908 retained drawing names preserve the original coordinates. The [AMAPSim symbol library, AMAP (CIRAD)](https://github.com/VEZY/PlantGeom.jl/blob/v0.21.0/data/AMAPSim-LICENSE.md) is distributed under CC BY 4.0.
- Create or edit skeletons for 369 leaf and leaflet drawings, including 105 with initial guides. Save a JSON guide and reuse it in Julia with `skeleton="feujaca.skeleton.json"`. The gallery also exports static OBJ files and GLB files with skinning when a skeleton is available.
- Prescribe bend and twist in degrees, model gravity on supported blades or articulate individual branches of a compound leaf. Historical drawings can already contain sag. An explicit assumption about the unloaded shape is required before applying gravity.

## Breaking changes and migration

- Prefer `organ_prototype` for new models. Advanced point-map code must qualify `PointMapPrototype`, `LaminaMidribMap`, `LaminaTwistRollMap`, `LaminaAnticlasticWaveMap`, `ComposedPointMap` and `PointMapFrame` with `PlantGeom.`.
- With PlantSimEngine, pass the source MTG node to `grow_length!`, `grow_width!` and `set_growth_attributes!`. For example, use `grow_length!(source_node(model, status); delta=0.03)`. Inside a kernel, use `source_node(context)`. Supply initial simulation values explicitly.
- Numeric reconstruction aliases skip absent values, `nothing` and `missing`. The first remaining value in priority order must be numeric. Invalid values raise `ArgumentError`.

## Geometry fixes and performance

- Correct extrusion winding, lamina orientation and normal transformations. Use `OrientedPointMap` to declare the handedness of a custom map.
- Handle identity transforms directly during reconstruction, preserving precision for large translations.
- Batch `NamedTuple` updates on columnar MTG nodes. MultiScaleTreeGraph 0.16.1 shares the row lookup across these writes. Version 0.16.0 remains supported.
- Extend Meshes support through 0.60. Julia 1.10 remains the minimum.

[Full changelog](https://github.com/VEZY/PlantGeom.jl/compare/v0.20.0...v0.21.0)
