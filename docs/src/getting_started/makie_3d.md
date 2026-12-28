# 3D Plotting with Makie.jl

!!! info "Page Info"
    - **Audience:** Beginner to Intermediate
    - **Prerequisites:** MTG with geometry and a Makie backend
    - **Time:** 12 minutes
    - **Output:** Interactive and static 3D plant renders

`PlantGeom` uses [`Makie.jl`](https://makie.juliaplots.org/stable/) to make the 3d plots. This way the plots you make using `PlantGeom` support all the nice possibilities offered by Makie, such as making sub-plots, interactive plots...

If you only want the shortest path to a first plot, start with
[Quickstart: 3D Plot](showcase.md). This page is the more detailed plotting guide.

## Interactive plot

Here comes the fun part! We can make 3D representations of the plants based on the geometry of each of its nodes.

If you read your MTG from an OPF file, the 3D geometry should already be computed, so you just have to `plantviz()` the MTG.

Because we're plotting the interactive plot in the webpage, we must use `Bonito` first (no need when using Julia from the REPL or VS Code):

```@example 1
using Bonito
Page()
```

Then we can plot our interactive 3D plant:

```@example 1
using PlantGeom, WGLMakie
WGLMakie.activate!() # hide
mtg = read_opf(joinpath(dirname(dirname(pathof(PlantGeom))),"test","files","simple_plant.opf"))
plantviz(mtg)
```

!!! warning
    The plot may take some time to appear on your screen.

Note that the plot is interactive. This is because we use `WGLMakie` as a plotting backend. You can also use `GLMakie` for better performance, or `CairoMakie` if you want a fast, non-interactive plot.

## Ground and shadows

Use `ground=:auto` to see a directional shadow. On a plant with no ground
cells this adds a neutral plane at z = 0 for display only. It leaves the
camera bounds unchanged. If you already used [`add_ground!`](@ref), pass
the prepared scene or its MTG to `plantviz`. For example, with the MTG above,

```julia
scene = prepare_scene(mtg)
add_ground!(scene; xy_bounds=(-2., -2., 2., 2.), nx=3, ny=4, z=-0.1)
plantviz(scene; ground=:auto)
```

The preview uses the existing ground at its own elevation. It subdivides
the displayed triangles to capture a shadow even within a single large
tile. Colours and transparency come from the original mesh. Filtering out
ground cells hides them, and ground cells never cast shadows themselves.
The default `ground=false` keeps existing cells visible with ordinary
lighting. `ground=true` is an alias for `:auto`.

The projection uses a fixed light direction and a coverage mask. It is
intended for inspection, with no change to scene area, radiation calculations
or exported geometry. The receiver marker belongs to the in-memory scene.
Reloaded OPF surfaces and arbitrary flat meshes have no such marker.
For picking on the refined mesh, `plot.render_face2node[]` gives the owning
node of each displayed face. `plot.face2node[]` still describes the native mesh.

## Colors

```@setup 2
using PlantGeom, CairoMakie, MultiScaleTreeGraph
using Bonito
Page()
CairoMakie.activate!()
mtg = read_opf(joinpath(dirname(dirname(pathof(PlantGeom))),"test","files","coffee.opf"))
ref_meshes = get_ref_meshes(mtg);
ref_meshes_by_id = mtg[:ref_meshes];
transform!(mtg, :Area => (x -> [x*i for i in 1:12]) => :dummy_var, ignore_nothing = true)
```

### Note about the backend

In this section, we will use the coffee plant provided as an example OPF file from the package. This one is more realistic than the tiny plant shown above. But because it is bigger, we will only provide static images instead of interactive plots. If you want to plot the interactive plots, you can execute the example code from below using `GLMakie` or `WGLMakie` instead of `CairoMakie` simply by replacing:

```julia
using CairoMakie
```

By:

```julia
using GLMakie
```

### Default colors

The default behavior of `plantviz(mtg)` -without providing colors- is to use
the color of each reference mesh as the color of the corresponding node mesh.
In other words, a leaf in a tree will be colored with the same color as the
reference mesh used to represent it. For plotting, use
`get_ref_meshes(mtg)` (list of meshes). For OPF-stable IDs, use
`mtg[:ref_meshes]` (dictionary keyed by shape IDs).

```@example 2
using PlantGeom, CairoMakie
CairoMakie.activate!()

file = joinpath(dirname(dirname(pathof(PlantGeom))),"test","files","coffee.opf")
mtg = read_opf(file)

ref_meshes = get_ref_meshes(mtg)
ref_meshes_by_id = mtg[:ref_meshes]
```

Then we can plot them in sequence:

```@example 2
plantviz(ref_meshes)
```

Here we are looking at the reference meshes used to build the plant. Those meshes are then transformed by transformation matrices from each node to make the mesh of that node. So by default the color used for the nodes will be taken from these reference meshes.

If we plot the coffee plant without providing any color, we would get:

```@example 2
plantviz(mtg)
```

### Single color

Now we can change the color of all meshes by providing a single color:

```@example 2
plantviz(mtg, color = :gray87)
```

### Map color to reference meshes

We can also associate a new color to each reference mesh.

We can get the default color of each reference mesh by using:

```@example 2
get_ref_meshes_color(ref_meshes_by_id)
```

Now we know there are two reference meshes, one for a cylinder called "Mesh0" colored in brown, and a second one for the leaf that is green.

To update their colors we can simply pass a dictionary mapping reference-mesh
names to colors like so:

```@example 2
plantviz(mtg, color = Dict("Mesh0" => :gray87, "Mesh1" => "#42A25ABD"))
```

If we want to update the second reference mesh only (the leaves), we would do:

```@example 2
plantviz(mtg, color = Dict("Mesh1" => "#42A25ABD"))
```

### Map color to attributes

Maybe the most interesting coloring option is to color by attribute.

Indeed, each node in the MTG can have specific attributes, *e.g.* an area, a temperature...

You can see which attributes are available in an MTG using:

```@example 2
print(names(mtg))
```

We can see that we have an attribute called `:Area`. Let's color each organ by its area:

```@example 2
plantviz(mtg, color = :Area)
```

Of course all Makie commands are available. For example we can zoom-in the plot using `scale!`, and add a colorbar:

```@example 2
f, ax, p = plantviz(mtg, color = :Area)
CairoMakie.scale!(p, 1.5, 1.5, 1.5) # we zoom-in a little bit
CairoMakie.Colorbar(f[1,2], label = "Area")
f
```

`CairoMakie.Colorbar` computations does not scale very well with very large scenes. This is why we also provide `colorbar` instead:

```@example 2
f, ax, p = plantviz(mtg, color = :Area)
colorbar(f[1, 2], p)
f
```

### Map color to vertices

```julia
# Compute the z position of each vertices in each mesh:
transform!(
    mtg,
    (x -> [v[3] for v in GeometryBasics.coordinates(refmesh_to_mesh(x))]) => :z_vertex,
    filter_fun=node -> hasproperty(node, :geometry),
)
plantviz(mtg, color = :z_vertex, color_mode = :vertex)
```

!!! note
    Per-vertex coloring is best supported with GLMakie. CairoMakie produces static outputs; WGLMakie may not render distinct vertex colors in all cases.

### Map time step to color

The MTG attributes can have several values, for example a value for each time step of a simulation. For example, let's make a dummy variable with 12 time-steps, each value being the area time the time step:

```@example 2
transform!(mtg, :Area => (x -> [x*i for i in 1:12]) => :dummy_var, ignore_nothing = true)
```

Now we can plot the plant with the color of each organ being the value of the dummy variable at time step 1 using `color_mode = :node` together with the `index` keyword argument:

```@example 2
f, ax, p = plantviz(mtg, color = :dummy_var, color_mode = :node, index = 1)
colorbar(f[1, 2], p)
f
```

We can even make a video out of it:

```@example 2
f, ax, p = plantviz(mtg, color = :dummy_var, color_mode = :node, index = 1)
colorbar(f[1, 2], p)

record(f, "coffee_steps.mp4", 1:12, framerate=2) do timestep
    p.index[] = timestep
end
```

`color_mode` is explicit to avoid ambiguity:

- `:node`: scalar per node, or one value per timestep with `index`
- `:vertex`: one value per vertex, or one vertex field per timestep with `index`
- `:auto`: only scalar attributes; array-valued attributes must opt into `:node` or `:vertex`

![](coffee_steps.mp4)

## Performance and Caching

- Merged rendering: PlantViz renders using a single merged mesh by default for responsiveness, even if geometry lives per node.
- Scene cache: The merged `SimpleMesh` and `face2node` mapping are cached on the MTG root as a single entry. Re-coloring reuses the same mesh, which means the second plot will be computed more quickly.
- Invalidating: If geometry changes, you can call `PlantGeom.bump_scene_version!(mtg)` to invalidate the cache.
- Backends: For large scenes, prefer `GLMakie` for interactive work; `CairoMakie` for fast, static figures; `WGLMakie` for web.
