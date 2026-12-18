import PlantGeom

"""Identify deformation axes on complete blades and leaflets in the SMB collection."""
function drawing_guide_index()
    result = Dict{String,Symbol}()
    open(PlantGeom._organ_table()) do io
        readline(io)
        for line in eachline(io)
            fields = split(line, '\t'; keepempty=true)
            name, organ, title = fields[1], fields[2], fields[5]
            fields[9] == "keep" && organ in ("leaf", "leaflet") || continue
            name in PlantGeom._TRACED_BLADES && continue
            # Exclude parts, clusters and illustrations of venation alone.
            occursin(r"\b(base|tip|middle|section|segment|cluster|veins|paired)\b"i, title) &&
                continue
            mesh = PlantGeom.reference_mesh(name).mesh
            p = PlantGeom.GeometryBasics.coordinates(mesh)
            f = PlantGeom.GeometryBasics.faces(mesh)
            if !isnothing(PlantGeom._detect_compound(p, f))
                result[name] = :compound
            elseif !occursin(r"\b(compound|trifoliate|frond)\b"i, title) &&
                   !isnothing(PlantGeom._detect_blade(p, f))
                result[name] = :blade
            end
        end
    end
    return result
end

function write_drawing_guide_index(path=joinpath(pkgdir(PlantGeom), "data", "leaf_guides.tsv"))
    index = drawing_guide_index()
    open(path, "w") do io
        println(io, "name\tkind")
        for name in sort!(collect(keys(index)))
            println(io, name, '\t', index[name])
        end
    end
    return length(index)
end
