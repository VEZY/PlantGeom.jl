# Architecture Overview

!!! info "Page Info"
    - **Audience:** Advanced / Contributors
    - **Prerequisites:** familiarity with PlantGeom runtime APIs
    - **Time:** 12 minutes
    - **Output:** High-level architecture and data-flow mental model

This package bridges Plant MTGs with meshes and high‑performance visualization.

```text
Import or grow a plant ──► MTG with organ geometries
                                │
                                ├──► refmesh_to_mesh(node) ──► One organ
                                │
                                ▼
                       Direct scene assembly ◄── Unchanged blocks on refresh
                                │
                                ▼
                 GeometryBasics.Mesh + face2node
                                │
                                ├──► SceneGeometry with per-node summaries
                                └──► plantviz (Makie)
```

- Core types: `RefMesh` stores template geometry; `Geometry` attaches a `ref_mesh` and a `CoordinateTransformations.Transformation` (`Translation`, `LinearMap`, `AffineMap`, composed with `∘`) to an MTG node attribute `:geometry`; `PointMappedGeometry` reuses a `RefMesh` while deforming it through a concrete point map; `ExtrudedTubeGeometry` stores per-node procedural tube parameters (path/profile scaling/material/transform) and generates meshes on demand.
- IO: `read_opf`/`read_ops` populate MTG nodes and scene transforms; `write_opf`/`write_ops` serialize meshes and transforms back to disk. `read_opf` stores root `:ref_meshes` as `Dict{Int,RefMesh}` keyed by OPF shape IDs (preserved as file values, typically 0-based). It supports `<faces><face>...</face></faces>` meshes (including polygon triangulation), and `read_ops` can read legacy OPS rows via `read_ops(...; relaxed=true, assume_scale_column=false, ...)`. OPS object transforms (`rotation`, `scale`, `inclinationAzimut`/`inclinationAngle`, `pos`) are applied at load time. `#[Archimed] ...` section headers are optional; missing `functional_group` values default to `""` unless strict mode is requested.
- Use `refmesh_to_mesh(node)` when you need one organ in scene coordinates. When building a whole scene, PlantGeom writes placed points straight into the scene arrays. Extruded tubes still generate a local surface before placement.
- Visualization: `plantviz` builds on Makie’s ComputeGraph. It maps colors from attributes or user dictionaries via `get_mtg_color`/`get_color`/`get_colormap`, wires them as compute nodes with `map!`, and renders the merged mesh once.

Minimal example

```julia
using PlantGeom
opf = read_opf("test/files/simple_plant.opf")
fig, ax, plt = plantviz(opf)       # visualize
```

## Color Mapping & Caching

```text
User input to plantviz(color=..., colormap=..., colorrange=...)
          │
          ▼
  get_mtg_color / get_ref_meshes_color   get_colormap
          │                                │
          ▼                                ▼
      get_color_range ◄──────────── optional user colorrange
          │
          ▼
Per-node color values (or per-refmesh/per-vertex inputs)
          │             ┌─────────────────────────────────────────┐
          ├────────────►│ Cache: UUIDs-based attribute on MTG     │
          │             │ (e.g., :_cache_<hash>) holds Observables│
          ▼             └─────────────────────────────────────────┘
 Makie plot attributes (colormap, colorrange, color per vertex)
          │
          ▼
        plantviz recipe renders via GeometryBasics/Makie
```

- Inputs: single color, `Dict("RefMeshName" => color)`, attribute symbol (e.g., `:z_max`), or per-vertex arrays. A vector of colors/symbols per node is also supported; it expands to per-face colors using the `face2node` mapping of the merged mesh.
- Mapping: `get_colormap` resolves a `ColorScheme`; `get_color_range` derives or validates ranges; `get_color` maps values to colors.
- Caching:
  - Per-node color caches (UUID-derived Observables) for interactive updates when plotting per-node geometry.
  - Scene cache on the root (`:_scene_cache`) as a single-entry NamedTuple `(hash, mesh, face2node)`. The `hash` encodes the scene version and relevant options (filters). Invalidate with `bump_scene_version!(mtg)`.

### Rendering Model (Merged by Default)

- `prepare_scene` and the renderer share a mesh writer. It visits selected nodes in MTG order, estimates capacity from known reference meshes and writes transformed vertices and triangles into the final arrays. Each leaf computes its skeleton pose once. Custom geometry sources can still implement `geometry_to_mesh`.
- Colors: computes a single per-vertex color array and passes it to Makie. Attribute colors honor `colormap` and `colorrange`; dictionary inputs by refmesh are supported; per-vertex dictionaries pass through directly.
- Mapping: `face2node` is stored alongside the merged mesh in `:_scene_cache` to map triangles back to node IDs. This enables expanding per-node color vectors to per-face arrays.
- Use: `plantviz(opf, color=:z_max)`; invalidate cache after geometry/attribute changes via `bump_scene_version!(opf)`. The merged mesh and `face2node` are reused across color updates.

## Key Components

- `build_merged_mesh_with_map(mtg; ...)` returns `(merged::GeometryBasics.Mesh, face2node::Vector{Int})`. The `face2node` array maps each triangle back to its originating node ID.
- `refresh_scene` copies unchanged blocks into a new mesh and adjusts their vertex indices when an earlier organ has changed size or disappeared. See [Update a scene after growth](build_and_simulate_3d_plants/scene_assembly.md#Update-a-scene-after-growth).
- Scene cache helpers:
  - `scene_version`, `bump_scene_version!`: version the scene to invalidate cache.
  - `scene_cache_key`: builds a stable key for the current selection/options.
  - `get_cached_scene`, `set_cached_scene!`: retrieve/store a single cached scene `(hash, mesh, face2node)` on the MTG root.
- PlantViz recipe (Makie): defines attributes (`color`, `color_mode`, `colormap`, `colorrange`, etc.) and derives compute nodes with `map!` (`:colorant`, `:color_mode_resolved`, `:colormap_resolved`, `:colorrange_resolved`, `:index_resolved`). The plot calls into a helper that computes or retrieves the merged scene and computes vertex colors as needed.

## Performance Notes

- Merging: performed in one pass; avoid repeated pairwise merges. Connectivity indices are reindexed with a running vertex offset.
- face2node: built with a single preallocated vector, filling by contiguous slices per node to minimize allocations.
- Colors: computed once per render and are not cached in the scene cache; only the merged mesh and face2node are cached to reduce invalidation churn.
