import JSON, PlantGeom

# A per-page chunk keeps browsing and local file:// use independent of a Julia
# server. Copy only the assets we own, never the source artifact or its paths.
function export_organ_library(folder; historical=false)
    historical && get(ENV, "CI", "false") == "true" &&
        error("The historical drawing collection is for local previews only.")
    rows = PlantGeom.mesh_catalogue(; historical)
    historical && !any(r -> r.source === :amapsim, rows) &&
        error("Install the optional AMAPsim collection before building a local preview.")
    isdir(folder) && !isempty(readdir(folder)) &&
        error("Export to an empty folder to avoid mixing collections.")
    mkpath(joinpath(folder, "data"))
    for file in ("index.html", "gallery.js", "gallery.css")
        cp(joinpath(@__DIR__, "organ-library", file), joinpath(folder, file))
    end
    # Keep known examples near the top and the unclassified shapes last.
    sort!(rows; by=r -> r.source === :builtin ? 0 :
          r.name in ("feumeri", "fleumeri", "frumeri", "feulit2", "fleu101", "aigu101") ? 1 :
          r.confidence == :linked ? 2 : r.confidence == :unknown ? 4 : 3)
    index = NamedTuple[]
    gb = PlantGeom.GeometryBasics
    for (number, batch) in enumerate(Iterators.partition(rows, 16))
        chunk = "data/$number.js"
        shapes = Dict{String,NamedTuple}()
        for row in batch
            # The snippet and OBJ describe exactly the geometry shown here.
            options = row.name == "cereal" ? (; length=0.5, width=0.05, bend=32, twist=18) :
                      row.name == "broadleaf" ? (; length=0.25, width=0.10, rest_bend=6,
                                                    load=0.10, rigidity=0.002) : NamedTuple()
            mesh = PlantGeom.reference_mesh(row.name; options...).mesh
            points = [v for p in gb.coordinates(mesh) for v in p]
            faces = Int[Int(i)-1 for f in gb.faces(mesh) for i in f]
            all(isfinite, points) && !isempty(faces) &&
                all(i -> 0 <= i < length(points) ÷ 3, faces) || error("Invalid drawing $(row.name)")
            shapes[row.name] = (; points, faces)
            args = join(("$k=$v" for (k,v) in pairs(options)), ", ")
            suffix = isempty(args) ? "" : "; $args"
            code = "reference_mesh($(repr(row.name))$suffix)"
            push!(index, (; row..., chunk, code))
        end
        write(joinpath(folder, chunk), "Object.assign(window.plantShapes,", JSON.json(shapes), ");")
    end
    write(joinpath(folder, "catalogue.js"), "window.plantCatalogue=", JSON.json(index), ";")
    return length(index)
end
