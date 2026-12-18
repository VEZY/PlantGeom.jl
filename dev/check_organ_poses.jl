# Run in the docs environment with Node on PATH. The optional collection
# is checked only on request, and the temporary files stay local.
include(joinpath(@__DIR__, "..", "docs", "export_organ_library.jl"))

function check_organ_poses(; historical=false)
    gb = PlantGeom.GeometryBasics
    mktempdir() do folder
        export_organ_library(folder; historical)
        cases = NamedTuple[]
        function record(name, params)
            mesh = PlantGeom.reference_mesh(name; params...).mesh
            points = [v for p in gb.coordinates(mesh) for v in p]
            faces = Int[Int(i) - 1 for f in gb.faces(mesh) for i in f]
            push!(cases, (; name, params, points, faces))
        end
        for name in ("pinnate", "palmate")
            n = name == "pinnate" ? 7 : 5
            record(name, NamedTuple())
            record(name, (; bend=25, twist=12, leaflet_bend=30, leaflet_twist=-15))
            record(name, (; bend=-10, leaflet_bend=collect(1:n), leaflet_twist=collect(-n:-1)))
        end
        for name in ("cereal", "broadleaf", "lobed")
            dims = (; length=0.25, width=0.10)
            record(name, dims)
            record(name, (; dims..., bend=45, twist=-10))
            record(name, (; dims..., rest_bend=6, twist=15, load=0.1, rigidity=0.002))
        end
        if historical
            for name in ("feumeri", "feulit2")
                record(name, (; bend=0))
                record(name, (; bend=-8, twist=35))
            end
        end
        write(joinpath(folder, "poses.json"), JSON.json(cases))
        script = joinpath(@__DIR__, "check_organ_poses.cjs")
        run(`node $script $folder`)
        return length(cases)
    end
end
