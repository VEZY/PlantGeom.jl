import JSON, PlantGeom

# Encode the change of frame for each measured segment. Indices into arrays
# are zero-based in the browser. The root has no parent.
function drawing_bindings(ref)
    tree = PlantGeom._estimate_guide(ref, :compound)
    b = PlantGeom._drawing_bindings(PlantGeom.GeometryBasics.coordinates(ref.mesh), tree)
    axes = [(; id=i-1, parent=i == 1 ? -1 : 0) for i in eachindex(tree.paths)]
    segments = [(; parent=s.parent-1, axis=s.axis-1, s.length, s.u0, s.u1,
                  frame=Tuple(s.frame)) for s in b.segments]
    vertices = [(k-1, t, offset...) for (k,t,offset) in b.vertices]
    return (; axes, segments, vertices)
end

# Static chunks work over HTTP and file://. Ship only the selected shapes.
function export_organ_library(folder; historical=true)
    rows = PlantGeom.mesh_catalogue(; historical)
    isdir(folder) && !isempty(readdir(folder)) &&
        error("Export to an empty folder to avoid mixing collections.")
    mkpath(joinpath(folder, "data"))
    for file in ("index.html", "gallery.js", "gallery.css", "blades.js", "compound.js", "wind.js")
        cp(joinpath(@__DIR__, "organ-library", file), joinpath(folder, file))
    end
    if historical
        cp(joinpath(pkgdir(PlantGeom), "data", "AMAPSim-LICENSE.md"),
           joinpath(folder, "AMAPSim-LICENSE.md"))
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
                      row.name == "lobed" ? (; length=0.25, width=0.1625) :
                      row.name == "bipinnate" ?
                          (; bend=18, twist=8, branch_bend=20, branch_twist=6,
                             leaflet_bend=14, leaflet_twist=8) :
                      row.name in ("pinnate", "palmate") ?
                          (; bend=18, twist=12, leaflet_bend=20, leaflet_twist=8) :
                      row.name == "broadleaf" ? (; length=0.25, width=0.10, rest_bend=6,
                                                    load=0.10, rigidity=0.002) : NamedTuple()
            ref = PlantGeom.reference_mesh(row.name; options...)
            mesh = ref.mesh
            points = [v for p in gb.coordinates(mesh) for v in p]
            faces = Int[Int(i)-1 for f in gb.faces(mesh) for i in f]
            all(isfinite, points) && !isempty(faces) &&
                all(i -> 0 <= i < length(points) ÷ 3, faces) || error("Invalid drawing $(row.name)")
            if row.name in ("pinnate", "palmate", "bipinnate")
                bindings = PlantGeom._compound_bindings(Symbol(row.name))
                shapes[row.name] = (; bindings, faces, options)
            elseif :mechanical in row.modes
                # The rest vertices retain section width and longitudinal position.
                flat = PlantGeom._leaf_grid(Symbol(row.name)).mesh
                rest = [v for p in gb.coordinates(flat) for v in p]
                shapes[row.name] = (; points, faces, rest, options, segments=PlantGeom._LEAF_SEGMENTS)
            elseif row.skeleton === :compound
                bindings = drawing_bindings(ref)
                shapes[row.name] = (; points=Float64.(points), faces, bindings, options)
            elseif row.skeleton in (:traced, :blade)
                # Match the guide's precision. A rounded Float32 abscissa on
                # a joint can otherwise fall on the far side of the joint in JS.
                points = Float64.(points)
                guide = PlantGeom._drawing_midrib(ref)
                shapes[row.name] = (; points, faces, guide)
            else
                shapes[row.name] = (; points, faces)
            end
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
