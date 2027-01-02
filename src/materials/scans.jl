"""
    BotanicalScan(; albedo=nothing, normal=nothing, roughness=nothing,
                  strength=1, color_weight=strength, normal_weight=strength,
                  roughness_weight=strength, normal_format=:opengl, repeat=(1, 1),
                  reference=nothing)
    BotanicalScan(scan; strength=nothing, color_weight, normal_weight, roughness_weight, repeat)

Blend a set of texture maps with any botanical material via its `scan` keyword.
Supply one or more matrices in image order (row, column) with the top left
corner at UV (0, 0). Use sRGB colours for albedo, linear RGB values for tangent
normals and linear numbers or grayscale values for roughness. Values must lie
in [0, 1]. Set `normal_format=:directx` to invert the green channel.

Each weight ranges from pure procedural (0) to pure scan (1). Missing maps
remain procedural. Colours mix in linear RGB and normals are renormalized.
`repeat=(nu, nv)` tiles the scan in UV space. Use seamless images for tiling.
The constructor copies the maps. Share a scan between materials and treat the
stored arrays as read-only. To vary the mixing weights or tiling while reusing
the same image storage, use `BotanicalScan(scan; color_weight=0.25)`. Pass
`strength` to change all three weights at once.

With the default `reference=nothing`, full colour weight replaces pigmentation.
Use `reference=:mean` to apply the scan's local colour variations to the
procedural pigment at every age or ripeness. PlantGeom divides each linear
RGB channel by its image mean, then multiplies by the procedural colour.
For registered upper and lower surfaces you can pass the same sRGB colour
as `reference` to both scans to preserve differences in brightness.

```julia
grain = BotanicalScan(roughness=[0.6 0.9; 0.7 0.5], strength=0.4)
bark_material(:oak; scan=grain)
```
"""
struct BotanicalScan
    albedo::Union{Nothing,Matrix{SVector{3,Float32}}}
    normal::Union{Nothing,Matrix{SVector{3,Float32}}}
    roughness::Union{Nothing,Matrix{Float32}}
    color_weight::Float32
    normal_weight::Float32
    roughness_weight::Float32
    repeat::NTuple{2,Int}
    reference::Union{Nothing,SVector{3,Float32}}
end

function _scan_reference(image, reference)
    isnothing(reference) && return nothing
    isnothing(image) && throw(ArgumentError("A colour reference needs an albedo map"))
    if reference === :mean
        # Accumulate in Float64 even for large maps. Keep dark and absent
        # channels bounded when converting the scan to relative reflectance.
        ref = sum(p -> SVector{3,Float64}(p), image) / length(image)
        return max.(SVector{3,Float32}(ref), 1f-5)
    end
    reference isa Colorant || throw(ArgumentError("Expected :mean or an sRGB colour"))
    ref = _linear_pigment(reference)
    all(>(0), ref) || throw(ArgumentError("Reference channels must be positive"))
    return ref
end

function BotanicalScan(scan::BotanicalScan; strength=nothing,
    color_weight=something(strength, scan.color_weight),
    normal_weight=something(strength, scan.normal_weight),
    roughness_weight=something(strength, scan.roughness_weight), repeat=scan.repeat,
    reference=missing)
    isnothing(strength) || _fraction(strength, :strength)
    ref = ismissing(reference) ? scan.reference : _scan_reference(scan.albedo, reference)
    return BotanicalScan(scan.albedo, scan.normal, scan.roughness,
        _fraction(color_weight, :color_weight), _fraction(normal_weight, :normal_weight),
        _fraction(roughness_weight, :roughness_weight), _check_repeat(repeat), ref)
end

function _check_repeat(repeat)
    repeat isa Tuple{Integer,Integer} && all(x -> 1 <= x <= typemax(Int), repeat) ||
        throw(ArgumentError("Expected two positive integer repeat counts"))
    return Int.(repeat)
end

function _scan_image(f, image)
    isnothing(image) && return nothing
    image isa AbstractMatrix && !isempty(image) ||
        throw(ArgumentError("Expected a nonempty image matrix"))
    return map(f, image)
end

function _scan_normal(c, flip)
    rgb = convert(RGB{Float32}, c)
    n = 2f0 * SVector(rgb.r, rgb.g, rgb.b) .- 1f0
    all(x -> -1 <= x <= 1, n) && n[3] >= -1f0 / 255 ||
        throw(ArgumentError("Expected tangent normals facing out of the surface"))
    # Keep a positive z even for horizontal normals rounded to RGB8. This
    # also prevents two opposite texels from cancelling during interpolation.
    n = SVector(n[1], flip ? -n[2] : n[2], max(1f-6, n[3]))
    return n / norm(n)
end

function BotanicalScan(; albedo=nothing, normal=nothing, roughness=nothing, strength=1,
    color_weight=strength, normal_weight=strength, roughness_weight=strength,
    normal_format=:opengl, repeat=(1, 1), reference=nothing)
    all(isnothing, (albedo, normal, roughness)) &&
        throw(ArgumentError("Supply at least one of albedo, normal or roughness"))
    normal_format in (:opengl, :directx) || throw(ArgumentError("Unknown normal format"))
    _fraction(strength, :strength)
    image = _scan_image(_linear_pigment, albedo)
    return BotanicalScan(
        image,
        _scan_image(c -> _scan_normal(c, normal_format === :directx), normal),
        _scan_image(c -> _fraction(Float32(c), :roughness), roughness),
        _fraction(color_weight, :color_weight), _fraction(normal_weight, :normal_weight),
        _fraction(roughness_weight, :roughness_weight), _check_repeat(repeat),
        _scan_reference(image, reference))
end

@inline _blend(a, b, weight) = (1f0 - weight) * a + weight * b

@inline function _scan_uv(scan, kind, u, v)
    nu, nv = scan.repeat
    return (u * nu, v * nv, kind !== :leaf || nu > 1, nv > 1)
end

@inline function _scan_axis(x, count, wrap)
    pos = x * count - 0.5f0
    i = floor(Int, pos)
    if wrap
        return mod1(i + 1, count), mod1(i + 2, count), pos - i
    end
    return clamp(i + 1, 1, count), clamp(i + 2, 1, count), pos - i
end

# Resample each map in its own resolution, at pixel centres.
@inline function _sample_scan(map, uv)
    u, v, wrap_u, wrap_v = uv
    x, x2, a = _scan_axis(u, size(map, 2), wrap_u)
    y, y2, b = _scan_axis(v, size(map, 1), wrap_v)
    return _blend(_blend(map[y, x], map[y, x2], a), _blend(map[y2, x], map[y2, x2], a), b)
end
