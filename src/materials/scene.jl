"""
    BotanicalMesh(id, mesh, material; uv=nothing)

Snapshot a 3D GeometryBasics mesh for rendering. The source stays untouched.
`id` identifies the organ. Pass a vector of UV pairs, a flat vector of
alternating u and v, or `(rows, columns)` for a regular blade grid. On leaves,
u runs from base to tip and v from one margin to the other, with the midrib at
v = 0.5. Existing UVs take precedence over automatic mapping.

The copy has Float32 positions, smooth normals and triangles. A cylindrical
seam may require two vertices at the same position with different UVs.
"""
struct BotanicalMesh
    id::Int
    mesh::GeometryBasics.NormalUVMesh{3,Float32,Face3}
    material::BotanicalMaterial
    function BotanicalMesh(id::Integer, mesh, material::BotanicalMaterial; uv=nothing)
        return new(id, _botanical_mesh(mesh, material.kind; uv), material)
    end
end

function _reference_uv(ref)
    isnothing(ref) && return nothing
    hasproperty(ref.mesh, :uv) && return ref.mesh.uv
    uv = ref.texture_coords
    return isnothing(uv) || isempty(uv) ? nothing : uv
end

function _organ_material(node, ref)
    if !isnothing(ref) && ref.material isa BotanicalMaterial
        return ref.material
    end
    name = MultiScaleTreeGraph.symbol(node)
    name in (:Leaf, :Leaflet, :Blade, :Lamina) && return leaf_material()
    name in (:Fruit, :Cherry, :Berry, :CoffeeCherry) && return fruit_material(:coffee)
    name === :Blueberry && return fruit_material(:blueberry)
    name === :Orange && return fruit_material(:orange)
    name === :Apple && return fruit_material(:apple)
    name === :Banana && return fruit_material(:banana)
    name === :Mango && return fruit_material(:mango)
    name === :CacaoPod && return fruit_material(:cacao)
    name === :OilPalmFruit && return fruit_material(:oil_palm)
    return bark_material()
end

"""
    botanical_meshes(mtg; materials=:auto, filter_fun=nothing, symbol=nothing,
                     scale=nothing, link=nothing)

Prepare renderable organs with the MTG node IDs. `materials` accepts a
single botanical material or a function of the node. Return `nothing` from
the function to skip an organ. With `:auto`, use the botanical material on
the reference mesh if present, then choose by symbol. Leaf, Leaflet, Blade
and Lamina use foliage. Blueberry, Orange, Apple, Banana, Mango, CacaoPod
and OilPalmFruit use their named presets. Fruit,
Cherry, CoffeeCherry and Berry use the coffee preset. Other symbols use bark.
No attributes are written to the MTG.

Use the result in [`plantviz`](@ref) or [`write_glb`](@ref).
"""
function botanical_meshes(mtg::MultiScaleTreeGraph.Node; materials=:auto,
    filter_fun=nothing, symbol=nothing, scale=nothing, link=nothing)
    parts = BotanicalMesh[]
    MultiScaleTreeGraph.traverse!(mtg; filter_fun, symbol, scale, link) do node
        has_geometry(node) || return
        ref = geometry_ref_mesh(node[:geometry])
        mat = if materials === :auto
            _organ_material(node, ref)
        elseif materials isa BotanicalMaterial
            materials
        elseif applicable(materials, node)
            materials(node)
        else
            throw(ArgumentError("Expected :auto, a botanical material or a node function"))
        end
        isnothing(mat) && return
        mat isa BotanicalMaterial || throw(ArgumentError("Expected a botanical material or nothing"))
        id = MultiScaleTreeGraph.node_id(node)
        push!(parts, BotanicalMesh(id, refmesh_to_mesh(node), mat; uv=_reference_uv(ref)))
    end
    return parts
end

function write_glb(path::AbstractString, mtg::MultiScaleTreeGraph.Node;
    resolution=512, meters_per_unit=1, owners=nothing, kwargs...)
    return write_glb(path, botanical_meshes(mtg; kwargs...); resolution, meters_per_unit, owners)
end

function write_glb(path::AbstractString, scene::SceneGeometry; kwargs...)
    meters_per_unit = Unitful.ustrip(u"m", 1.0 * scene_length_unit(scene))
    return write_glb(path, scene.mtg; meters_per_unit, owners=source_owners(scene), kwargs...)
end
