# Run in the docs environment with Node on PATH.
include(joinpath(@__DIR__, "..", "docs", "export_organ_library.jl"))

function check_organ_poses(; historical=true)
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
        for (name, n) in (("pinnate", 7), ("palmate", 5), ("bipinnate", 56))
            record(name, NamedTuple())
            record(name, (; bend=25, twist=12, leaflet_bend=30, leaflet_twist=-15))
            record(name, (; bend=-10, leaflet_bend=collect(1:n), leaflet_twist=collect(-n:-1)))
        end
        record("bipinnate", (; bend=18, twist=8, branch_bend=20, branch_twist=6,
                              leaflet_bend=14, leaflet_twist=8))
        record("bipinnate", (; length=0.37, width=0.20, bend=32, twist=-25,
                              branch_bend=collect(-40:10:30), branch_twist=[0,5,45,0,0,0,0,0],
                              leaflet_bend=collect(-28:27), leaflet_twist=collect(1:56)))
        for name in ("cereal", "broadleaf", "lobed")
            dims = (; length=0.25, width=0.10)
            record(name, dims)
            record(name, (; dims..., bend=45, twist=-10))
            record(name, (; dims..., rest_bend=6, twist=15, load=0.1, rigidity=0.002))
        end
        if historical
            for row in PlantGeom.mesh_catalogue(mode=:parametric)
                row.source === :amapsim || continue
                name = row.name
                record(name, (; bend=0))
                record(name, (; bend=-8, twist=35))
                if row.skeleton === :compound
                    n = PlantGeom.organ_prototype(name; bend=0).bindings.leaflets
                    record(name, (; bend=31, twist=12, leaflet_bend=collect(1:n),
                                    leaflet_twist=collect(-n:-1)))
                end
            end
        end
        write(joinpath(folder, "poses.json"), JSON.json(cases))
        script = joinpath(@__DIR__, "check_organ_poses.cjs")
        run(`node $script $folder $(historical ? "edit" : "examples")`)
        if historical
            for sample in JSON.parsefile(joinpath(folder, "edited.json"))
                name = sample["name"]
                skeleton = joinpath(folder, name * ".skeleton.json")
                params = (; (Symbol(k) => v for (k,v) in pairs(sample["params"]))...)
                mesh = PlantGeom.reference_mesh(name; skeleton, params...).mesh
                points = [v for p in gb.coordinates(mesh) for v in p]
                @assert all(isapprox.(points, sample["points"]; atol=1e-10))
            end
        end
        return length(cases)
    end
end
