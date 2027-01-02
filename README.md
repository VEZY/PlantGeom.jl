# PlantGeom.jl

[![Stable](https://img.shields.io/badge/docs-stable-blue.svg)](https://VEZY.github.io/PlantGeom.jl/stable)
[![Dev](https://img.shields.io/badge/docs-dev-blue.svg)](https://VEZY.github.io/PlantGeom.jl/dev)
[![Build Status](https://github.com/VEZY/PlantGeom.jl/actions/workflows/CI.yml/badge.svg?branch=main)](https://github.com/VEZY/PlantGeom.jl/actions/workflows/CI.yml?query=branch%3Amain)

[PlantGeom](https://github.com/VEZY/PlantGeom.jl), a package for everything 3D in plants.

## Try a leaf

```julia
using PlantGeom

blade = reference_mesh(:cereal; length=0.5, width=0.05, bend=32, twist=18)
leaf = reference_mesh(:bipinnate; bend=25, branch_bend=20, leaflet_twist=15)
drawings = mesh_catalogue(skeleton=:compound)
posed = reference_mesh("feujaca"; bend=18, leaflet_bend=25)
leaves = mesh_catalogue(mode=:mechanical)
prototype = organ_prototype(:broadleaf; rest_bend=6, load=0.1, rigidity=0.002)
```

[Browse the organ library](docs/src/geometry/organ_library.md) to compare a
fixed drawing, a measured profile and a leaf under its own weight.
PlantGeom includes 908 drawings from the AMAPSim symbol library, AMAP (CIRAD),
under [CC BY 4.0](data/AMAPSim-LICENSE.md). The code and procedural examples
use the [MIT licence](LICENSE).

## Build a custom leaf

Supply a single system of length units and angles in radians. The curve
returned by `add_lamina!` gives the centerline for a vein of decreasing radius.

```julia
using PlantGeom

organ = OrganMeshBuilder()
rib = add_lamina!(organ, (0, 0, 0), 0.0, deg2rad(28), 10.0, 4.0; drop=deg2rad(82))
add_tube!(organ, rib, range(0.06, 0.01; length=length(rib)))
leaf = RefMesh("leaf", to_geometrybasics(organ))
```

See the [assembly example](docs/src/geometry/procedural_geometry.md#assemble-an-organ-from-measured-dimensions)
for a custom outline, a petiole, two fruits and a 3D plot.

## Botanical materials

```julia
using PlantGeom

leaf = BotanicalMesh(1, lamina_mesh(0.13, 0.05), leaf_material(age=0.8))
write_glb("leaf.glb", [leaf])

skin = fruit_material(:blueberry; ripeness=0.8)
fruit = BotanicalMesh(2, reference_mesh(:berry).mesh, skin)
write_glb("fruit.glb", [fruit])
```

[Render a branch with RayMakie or open the GLB in Blender](docs/src/getting_started/botanical_materials.md).
Explore `leaf_presets()`, `fruit_presets()` and `bark_presets()` or blend your
own texture maps with a procedural surface using `BotanicalScan`. The Julia
exporter embeds the textures and keeps the organ IDs.
The [scan example](examples/botanical/scanned_surfaces.jl) shows both sides
of a leaf at three ages and apple and mango skins at three stages of ripeness.

## Introduction

The package is designed around [MultiScaleTreeGraph](https://github.com/VEZY/MultiScaleTreeGraph.jl) that serves as the basic structure for the plant topology and attributes.

The package provides different functionalities, the main ones being:

- IO for the OPF file format (see `read_opf` and `write_opf`);
- plotting using `plantviz` and `plantviz!`, optionally using coloring by attribute;
- mesh transformations using `transform_mesh!`

See the Architecture overview for a high-level data flow and performance notes:
- Docs: https://VEZY.github.io/PlantGeom.jl/dev/architecture/

Note that `:geometry` is a reserved attribute in nodes (*e.g.* organs) used for the 3D geometry. It is stored as a special structure (`Geometry`).

## Example usage

Read an example OPF:

```julia
using PlantGeom, MultiScaleTreeGraph

file = joinpath(dirname(dirname(pathof(PlantGeom))),"test","files","simple_plant.opf")
mtg = read_opf(file)
```

Plot the plant geometry:

```julia
using GLMakie # Choose a Makie backend here.
plantviz(mtg)
```

`plantviz` search for the `:geometry` attribute in the MTG nodes, and computes the meshes using the reference meshes and the transformation matrices to plot the 3d geometry of the plants.

Colour by attribute, *e.g.* using the mesh max Z coordinates:

```julia
transform!(mtg, zmax => :z_max, ignore_nothing = true)
plantviz(mtg, color = :z_max)
```

## Roadmap

- [x] Add `read_opf()`
- [x] Add `write_opf()`.
- [x] Use pointers to ref meshes instead of an index. It will be more simple then.
- [x] Add `read_ops()`
- [x] Add recipe for MTG diagram (no geometry )
- [ ] Import reference meshes from disk (e.g. export from blender): make a tutorial.
- [ ] Add tutorials:
  - [x] How to plot with Plots.jl
  - [x] How to plot with Makie.jl
  - [ ] How to build a geometry using attributes and reference meshes
  - [ ] How to build a plant + geometry manually and recursively
- [ ] Manage different kind of information into an MTG:
  - [x] Mesh for the nodes
  - [x] Reference meshes + transformation matrix (e.g. from OPF)
  - [ ] Reference meshes + Length and/or Width/diameter for scaling. If only Length, scale the whole mesh by a factor, if Length + Width, scale accordingly, etc... This would be a shortcut to using Meshes.jl's scaling.
- [x] Improve the OPF parser using e.g. our own XML parser. See <https://github.com/ordovician/PLists.jl> for an example pure Julia XML parser, and the corresponding [blogpost here](https://blog.devgenius.io/how-to-easily-write-an-xml-parser-in-julia-7cd02f19d8c6). Make the reading in parallel ? For reference, reading a 80Mo OPF takes 8Go of memory and 4.5 minutes... -> The issue came from SVectors that took forever to be allocated. I replaced them by normal vectors. It is much faster now (~11s on my computer).
- [ ] Make read_opf even faster (we should aim for e.g. 2-3s for an 80Mo OPF (largest file we have). We can make it parallel, but I think we can improve some things first (e.g. using structs instead of Dicts everywhere).
- [ ] Improve the OPF writer similarly.
- [ ] Add a section about the OPF format.
- [ ] Fix the example simple OPF -> use one cylinder only, fix the scales of each node.
- [ ] Fix the coffee OPF -> scales are wrong (Metamer = 6 -> 3, Leaf = 2 -> 3) + Fix the MTG accordingly
- [ ] Add tests using both simple_plant.opf and simple_plant.mtg to make sure both work the same way.
- [ ] Compute the vertex normals properly when writting the OPF to disk
