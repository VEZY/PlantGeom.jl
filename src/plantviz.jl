"""
    plantviz(mtg::MultiScaleTreeGraph.Node; kwargs...)
    plantviz(scene::SceneGeometry; kwargs...)
    plantviz!(mtg::MultiScaleTreeGraph.Node; kwargs...)

Vizualise the 3D geometry of an MTG (usually read from an OPF). This function search for
the `:geometry` attribute in each node of the MTG, and build the vizualisation using the
reference meshes and the associated transformation matrix.

# Arguments

- `mtg`: The MTG to be vizualised.
- `kwargs`: Additional arguments to be passed to `plantviz!`, wich includes: 
    - `color`: The color to be used for the plot. Can be a colorant, an attribute of the MTG (given as a Symbol), or a dictionary of colors for each reference mesh.
    - `color_mode=:auto`: How to interpret array-valued attributes. Use `:node` for per-node/timestep values and `:vertex` for per-vertex values. `:auto` only works for scalar attributes.
    - `colormap`: The colorscheme to be used for the plot. Can be a Symbol or a ColorScheme. 
    - `color_missing=RGBA(0, 0, 0, 0.3)`: The color to be used for missing values. Should be a colorant or a symbol of color.
    - `index`: An integer giving the index of the attribute value to be vizualised. Use it with `color_mode=:node` for per-timestep node values, or with `color_mode=:vertex` for per-vertex values stored as matrices or vectors of vectors.
    - `color_cache_name`: The name of the color cache. Should be a string (default to a random string).
    - `filter_fun`: A function to filter the nodes to be plotted. Should be a function taking a node as argument and returning a boolean.
    - `symbol`: Plot only nodes with this symbol. Prefer `Symbol` (or vector/tuple of symbols).
    - `scale`: Plot only nodes with this scale. Should be an Int or a vector of.
    - `link`: Plot only nodes with this link. Prefer `Symbol` (or vector/tuple of symbols).
    - `show_scene_boundary=false`: Draw the pure OPS `scene_dimensions` outline
      without adding geometry or a plotting cache to the MTG. See
      [`scene_boundary_mesh`](@ref).
    - `ground=false`: By default, draw existing geometry without projected
      shadows. Pass `ground=:auto` (or `true`) to project the visible plant
      triangles onto horizontal [`add_ground!`](@ref) cells at their own
      elevations. If the MTG has no such cells, render a temporary plane
      at z = 0. This option bypasses the MTG plot cache.
    - `materials=nothing`: Set `:auto`, a botanical material or a function of
      each node for a textured snapshot. See [`botanical_meshes`](@ref). You can
      also plot its result directly. Leave `ground=false` for textured meshes.
      Activate RayMakie for physical shading.
    - `texture_resolution=512`: Width of the botanical texture maps.
    
# Examples

```julia
using MultiScaleTreeGraph, PlantGeom, GLMakie

file = joinpath(dirname(dirname(pathof(PlantGeom))),"test","files","simple_plant.opf")
# file = joinpath(dirname(dirname(pathof(PlantGeom))),"test","files","coffee.opf")

mtg = read_opf(file)
plantviz(mtg)

# Then plot it again like before, and it will be faster:
plantviz(mtg)

# We can color the 3d plot with several options:
# With one shared color:
plantviz(mtg, color = :red)
# One color per reference mesh:
plantviz(mtg, color = Dict(1 => :burlywood4, 2 => :springgreen4, 3 => :burlywood4))

# Or just changing the color of some:
plantviz(mtg, color = Dict(1 => :burlywood4))

# Or coloring by mtg attribute, e.g. using the mesh max Z coordinates:
transform!(mtg, zmax => :z_max, ignore_nothing = true)
plantviz(mtg, color = :z_max)

# One color for each vertex of the refmesh 1:
vertex_color = get_color(1:nvertices(get_ref_meshes(mtg))[1], [1,nvertices(get_ref_meshes(mtg))[1]])
plantviz(mtg, color = Dict(1 => vertex_color))

# Or even coloring by the value of the Z coordinates of each vertex:
transform!(
    mtg,
    (x -> [v[3] for v in GeometryBasics.coordinates(refmesh_to_mesh(x))]) => :z_vertex,
    filter_fun=node -> hasproperty(node, :geometry)
)
plantviz(mtg, color = :z_vertex, color_mode = :vertex)

f,a,p = plantviz(mtg, color = :z_vertex, color_mode = :vertex)
p[:color] = :Length
```


    plantviz!(ref_meshes; kwargs...)

Plot all reference meshes in a single 3d plot using Makie.

# Examples

```julia
using PlantGeom, GLMakie

file = joinpath(dirname(dirname(pathof(PlantGeom))),"test","files","simple_plant.opf")
mtg = read_opf(file)
meshes = get_ref_meshes(mtg)

plantviz(meshes)
# With one shared color:
plantviz(meshes, color = :green)
# One color per reference mesh:
plantviz(meshes, color = Dict(1 => :burlywood4, 2 => :springgreen4, 3 => :burlywood4))
# Or just changing the color of some:
plantviz(meshes, color = Dict(1 => :burlywood4, 3 => :burlywood4))
# One color for each vertex of the refmesh 0:
plantviz(meshes, color = Dict(2 => 1:nvertices(meshes[2].mesh)))
```
"""
function plantviz end

"""
    plantviz!(mtg; [options])

Visualize the 3D meshes of an MTG using GeometryBasics and Makie.
This function adds the plot to an existing scene with `options` forwarded to [`plantviz`](@ref).
"""
function plantviz! end
