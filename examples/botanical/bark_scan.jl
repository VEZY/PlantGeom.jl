using PlantGeom
import Downloads, PNGFiles, SHA

# CC0 surface photogrammetry, approximately 1.2 m by 1.2 m.
# https://ambientcg.com/view?id=Bark014
const BARK014_URL = "https://ambientcg.com/get?file=Bark014_1K-PNG.zip"
const BARK014_SHA = "57b041e2b2494d7a044405317716db21accc9c876e0dfbc1480a6f0554a564ed"
const BARK014_MAPS = (
    Color="6a4bdc1b737cb5886c64495b3c9b7cd2a1ae568550c87594537319edc66819c6",
    NormalGL="efc1cc84fbbe018651a8b57147b7078a1e316cbeebf42ba6572ca7786a4771f9",
    Roughness="0675f21938dfca7db5632745e6ae42b3d38bd518ecff7d16e86c42f853bf90f1",
)

_matches(path, digest) = isfile(path) && bytes2hex(open(SHA.sha256, path)) == digest

"""
    bark_scan(cache; offline=false, kwargs...)

Read ambientCG's CC0 Bark 014 into a [`BotanicalScan`](@ref). Download and
check the 1K archive once, then keep the three verified PNGs in `cache`.
The first download requires `unzip`. Set `offline=true` to use only cached
maps. Extra keywords control scan weights and tiling.
"""
function bark_scan(cache; offline=false, kwargs...)
    filename(key) = "Bark014_1K-PNG_$(key).png"
    path(key) = joinpath(cache, filename(key))
    if !all(k -> _matches(path(k), BARK014_MAPS[k]), keys(BARK014_MAPS))
        offline && error("Missing or damaged Bark 014 maps in $cache")
        isnothing(Sys.which("unzip")) && error("Install unzip to extract Bark 014")
        mkpath(cache)
        mktempdir(cache) do temp
            zip = Downloads.download(BARK014_URL, joinpath(temp, "Bark014.zip"))
            _matches(zip, BARK014_SHA) || error("Unexpected Bark 014 archive checksum")
            for (key, digest) in pairs(BARK014_MAPS)
                png = joinpath(temp, filename(key))
                run(pipeline(`unzip -p $zip $(filename(key))`; stdout=png))
                _matches(png, digest) || error("Unexpected $key checksum")
                mv(png, path(key); force=true)
            end
        end
    end
    return BotanicalScan(; albedo=PNGFiles.load(path(:Color)),
        normal=PNGFiles.load(path(:NormalGL)), roughness=PNGFiles.load(path(:Roughness)),
        kwargs...)
end
