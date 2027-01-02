using PlantGeom
import Downloads, PNGFiles, SHA, TOML
include("fruit_projection.jl")

const SCAN_DIGESTS = TOML.parsefile(joinpath(@__DIR__, "scan_checksums.toml"))
const LEAF_ORIGIN = "https://cgbookcase.b-cdn.net/textures/thumbnails/GreenLeaf07_1K/"
const FRUIT_ORIGIN = "https://ambientcg.com/get?file="

_scan_valid(path) = isfile(path) &&
    bytes2hex(open(SHA.sha256, path)) == SCAN_DIGESTS[basename(path)]

# Only install a file after checking its digest. An offline run never
# requests data or creates a cache. Keep files owned by the caller intact.
function _scan_install(fetch, path, offline)
    _scan_valid(path) && return path
    ispath(path) && error("Checksum mismatch for $path. Move it before retrying.")
    offline && error("Missing cached scan $path")
    mkpath(dirname(path))
    mktempdir(dirname(path)) do temp
        file = joinpath(temp, basename(path))
        fetch(file)
        _scan_valid(file) || error("Unexpected checksum for $(basename(path))")
        mv(file, path)
    end
    return path
end

function _scan_download(cache, name, url, offline)
    return _scan_install(joinpath(cache, name), offline) do file
        Downloads.download(url * name, file)
    end
end

# Sample a pixel on the leaf. The eight public 1K maps have the same size.
function _leaf_pixel(image, x, y)
    i, j = floor(Int, x), floor(Int, y)
    a, b = Float32(x - i), Float32(y - j)
    pixel(r, c) = convert(RGB{Float32}, image[r, c])
    vec(p) = Vec3f(p.r, p.g, p.b)
    row(r) = (1 - a) * vec(pixel(r, i)) + a * vec(pixel(r, i + 1))
    return (1 - b) * row(j) + b * row(j + 1)
end

# Registration landmarks along the main vein, from tip to base in the
# original Green Leaf 07 images. The two sides already have matching
# handedness. Exclude the petiole and follow each side's own opacity mask.
function _leaf_maps(cache, side, offline)
    function load_map(kind)
        name = "GreenLeaf07_1K_$(side)_$kind.png"
        return PNGFiles.load(_scan_download(cache, name, LEAF_ORIGIN, offline))
    end
    color, normal, rough, mask = load_map.(("BaseColor", "Normal", "Roughness", "Opacity"))
    front = side === :front
    rows = front ? (26, 95, 190, 320, 455, 591, 705, 808, 844) :
                   (28, 99, 194, 323, 461, 596, 711, 814, 850)
    mid = front ? (342, 316, 305, 292, 282, 274, 266, 265, 270) :
                  (344, 318, 308, 294, 284, 276, 267, 266, 270)
    w, h = 1024, 512
    albedo = Matrix{RGB{Float32}}(undef, h, w)
    normals = similar(albedo)
    roughness = Matrix{Float32}(undef, h, w)
    for i in 1:w
        y = last(rows) - (i - 0.5) / w * (last(rows) - first(rows))
        k = findlast(r -> r <= y, rows)
        t = (y - rows[k]) / (rows[k + 1] - rows[k])
        row = view(mask, round(Int, y), :)
        inside(c) = c.r > 0.5
        lo, hi = findfirst(inside, row) + 1, findlast(inside, row) - 1
        center = clamp((1 - t) * mid[k] + t * mid[k + 1], lo, hi)
        for j in 1:h
            v = (j - 0.5) / h * 2 - 1
            x = center + v * (v < 0 ? center - lo : hi - center)
            rgb = _leaf_pixel(color, x, y)
            nx, ny, nz = _leaf_pixel(normal, x, y)
            albedo[j, i] = RGB{Float32}(rgb...)
            # Rotate clockwise so u points towards the tip. Convert DirectX
            # (green down) to OpenGL (green up) in the new tangent frame.
            normals[j, i] = RGB{Float32}(1 - ny, 1 - nx, max(nz, 0.5f0))
            roughness[j, i] = clamp(_leaf_pixel(rough, x, y)[1], 0f0, 1f0)
        end
    end
    return (; albedo, normal=normals, roughness)
end

"""
    leaf_scan(cache; offline=false, reference=RGB(0.39, 0.455, 0.295), kwargs...)

Load both faces of cgbookcase Green Leaf 07 (CC0). Use the same mid-tone
for both sides to retain their relative brightness as the pigment changes.
Pass `reference=nothing` for the original colours.

```julia
faces = leaf_scan(cache)
leaf_material(; faces..., age=0.25, veins=0)
```
"""
function leaf_scan(cache; offline=false, reference=RGB(0.39, 0.455, 0.295), kwargs...)
    load_side(s) = BotanicalScan(; _leaf_maps(cache, s, offline)..., reference, kwargs...)
    return (; scan=load_side(:front), back_scan=load_side(:back))
end

"""
    fruit_scan(preset, cache; offline=false, width=1024, reference=:mean, kwargs...)

Load the ambientCG apple or mango photogrammetry (CC0) and transfer its
texture atlas to a round organ. The default retains ripeness effects.
Use `reference=nothing` to keep the original skin colour.

```julia
skin = fruit_scan(:apple, cache)
fruit_material(:apple; scan=skin, ripeness=0.5)
```
"""
function fruit_scan(preset, cache; offline=false, width=1024, reference=:mean, kwargs...)
    preset in (:apple, :mango) || throw(ArgumentError("Expected :apple or :mango"))
    width isa Integer && 8 <= width <= 8192 || throw(ArgumentError("Expected width 8–8192"))
    name = preset === :apple ? "3DApple002" : "3DMango001"
    stem = name * "_SQ-2K-PNG"
    function extract(suffix)
        path = joinpath(cache, stem * suffix)
        return _scan_install(path, offline) do file
            isnothing(Sys.which("unzip")) && error("Install unzip to extract $name")
            archive = _scan_download(cache, stem * ".zip", FRUIT_ORIGIN, offline)
            run(pipeline(`unzip -p $archive $(basename(file))`; stdout=file))
        end
    end
    obj = extract(".obj")
    maps = PNGFiles.load.(extract.(("_Color.png", "_NormalGL.png", "_Roughness.png")))
    projected = _project_fruit(preset, obj, maps...; width)
    return BotanicalScan(; projected..., reference, kwargs...)
end
