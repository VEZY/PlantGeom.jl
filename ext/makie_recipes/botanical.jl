function Makie.plot!(plot::PlantViz{<:Tuple{AbstractVector{PlantGeom.BotanicalMesh}}})
    isnothing(plot.materials[]) || throw(ArgumentError("These meshes already have materials"))
    return _plot_botanical!(plot, plot.mtg[])
end

function _plot_botanical!(plot, parts)
    isnothing(plot.color[]) || throw(ArgumentError("Choose either materials or color"))
    plot.ground[] === false ||
        throw(ArgumentError("Set ground=false for textured botanical meshes"))
    isempty(parts) && return plot
    # One plot and one texture set per distinct material, not per organ.
    groups = PlantGeom.OrderedCollections.OrderedDict{
        PlantGeom.BotanicalMaterial,Vector{typeof(first(parts).mesh)}}()
    for part in parts
        push!(get!(valtype(groups), groups, part.material), part.mesh)
    end
    ray = Base.get_extension(PlantGeom, :PlantGeomRayMakie)
    for (mat, meshes) in groups
        maps = PlantGeom.botanical_textures(mat; resolution=plot.texture_resolution[])
        mesh = merge(meshes)
        attributes = if !isnothing(ray) && ray.active()
            back = isnothing(mat.back_scan) ? nothing :
                PlantGeom.botanical_textures(mat; resolution=plot.texture_resolution[], side=:back)
            (; material=ray.shader(mat, maps, back))
        elseif length(mesh.uv) == length(mesh.faces) &&
               Makie.current_backend() isa Module && nameof(Makie.current_backend()) == :CairoMakie
            # CairoMakie samples images at the vertices, but mistakes the
            # result for per-face data when the two counts coincide. Passing
            # the samples explicitly keeps its per-vertex shading path.
            h, w = size(maps.albedo)
            samples = map(mesh.uv) do (u, v)
                u = mat.kind === :leaf ? clamp(u, 0, 1) : mod(u, 1)
                x = 1 + round(Int, u * (w - 1))
                y = 1 + round(Int, clamp(v, 0, 1) * (h - 1))
                maps.albedo[y, x]
            end
            (; color=samples)
        else
            (; color=maps.albedo)
        end
        Makie.mesh!(plot, mesh; uv_transform=:transpose, visible=plot.visible,
            attributes...)
    end
    return plot
end
