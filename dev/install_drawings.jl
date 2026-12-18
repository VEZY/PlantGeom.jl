import Pkg
import PlantGeom

"""Install the full legacy archive for C++ comparisons. The gallery needs no installation."""
function install_drawings(archive::AbstractString)
    path = joinpath(pkgdir(PlantGeom), "Artifacts.toml")
    expected = Pkg.Artifacts.artifact_hash("amapsim_symbols", path)
    result = Pkg.Artifacts.create_artifact() do dir
        Pkg.PlatformEngines.unpack(archive, dir)
    end
    result == expected || error("This archive does not match the PlantGeom collection")
    return result
end
