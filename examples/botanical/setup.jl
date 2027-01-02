import Downloads, TOML, Tar

"""
    setup_botanical(directory; archives=nothing)

Prepare the optional RayMakie example in a new or empty directory with Julia 1.13
and `gzip`. Return its absolute path. The current environment stays active.

    include("examples/botanical/setup.jl")
    env = setup_botanical(mktempdir(; cleanup=false))

Start a Julia session in that project. Run `using Pkg; Pkg.instantiate()`
there before including `render.jl` from this checkout. Keep the directory while
using this environment. It contains the renderer sources.

To reuse downloaded archives, set `archives` to a directory containing the four
GitHub source tarballs named after each repository, e.g. `Makie.jl.tgz`.
"""
function setup_botanical(directory; archives=nothing)
    dest = abspath(directory)
    mkpath(dest)
    isempty(readdir(dest)) || throw(ArgumentError("Expected an empty directory: $dest"))
    root = normpath(joinpath(@__DIR__, "..", ".."))
    plant = TOML.parsefile(joinpath(root, "Project.toml"))
    required = ("Colors", "GeometryBasics", "LinearAlgebra")
    deps = Dict(name => plant["deps"][name] for name in required)
    deps["PlantGeom"] = plant["uuid"]
    deps["PNGFiles"] = "f57f5aa1-a3ce-4bc8-8ab9-96f992907883"
    deps["Metal"] = "dde4c033-4e86-420c-a63e-0dd931031962"
    sources = Dict("PlantGeom" => Dict("path" => root))
    compat = Dict("julia" => "1.13", "GeometryBasics" => "=0.5.13",
        "Metal" => "=1.13.0", "PNGFiles" => "=0.4.5")

    # Makie, ComputePipeline and RayMakie must come from the same revision.
    revisions = (
        ("MakieOrg/Makie.jl", "ea53f8c52da0775e7f94667bbf92b3e9d2d30115",
            ("Makie", "ComputePipeline", "RayMakie")),
        ("SimonDanisch/Mantle.jl", "913d194c2d56501ee282de7e9f082167a7e2f87f",
            ("Mantle", "Shaders")),
        ("JuliaGraphics/Hikari.jl", "ef19805bfce4ee04cb46c13c750b479cedb84bec", ("",)),
        ("JuliaGeometry/Raycore.jl", "ca74c3dac427e5101e3a3bbcdece72e4c11df24d", ("",)),
    )
    mktempdir(dest) do work
        mkdir(joinpath(work, "src"))
        for (repo, rev, packages) in revisions
            name = basename(repo)
            url = "https://codeload.github.com/$repo/tar.gz/$rev"
            archive = isnothing(archives) ?
                Downloads.download(url, joinpath(work, "$name.tgz")) :
                joinpath(archives, "$name.tgz")
            unpacked = joinpath(work, name)
            Tar.extract(`gzip -dc $archive`, unpacked)
            mv(joinpath(unpacked, "$name-$rev"), joinpath(work, "src", name))
            for subdir in packages
                path = normpath(joinpath("src", name, subdir))
                file = joinpath(work, path, "Project.toml")
                pkg = TOML.parsefile(file)
                # Replace upstream branch references only in these temporary copies.
                if haskey(pkg, "sources")
                    delete!(pkg, "sources")
                    open(io -> TOML.print(io, pkg; sorted=true), file, "w")
                end
                deps[pkg["name"]] = pkg["uuid"]
                sources[pkg["name"]] = Dict("path" => path)
            end
        end
        mv(joinpath(work, "src"), joinpath(dest, "src"))
    end
    project = Dict("deps" => deps, "sources" => sources, "compat" => compat)
    open(io -> TOML.print(io, project; sorted=true), joinpath(dest, "Project.toml"), "w")
    return dest
end
