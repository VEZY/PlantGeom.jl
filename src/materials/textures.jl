"""
    BotanicalMaterial <: Material

An immutable appearance for a rendering copy. Use [`leaf_material`](@ref),
[`fruit_material`](@ref) or [`bark_material`](@ref). Pigment is stored in
linear RGB. Parameters describe the appearance of the organ.
"""
struct BotanicalMaterial <: Material
    kind::Symbol
    pigment::SVector{3,Float32}
    roughness::Float32
    relief::Float32
    coat::Float32
    translucency::Float32
    veins::Int
    seed::UInt32
    pattern::Symbol
    senescence::Float32
    stage::Float32
    scan::Union{Nothing,BotanicalScan}
    back_scan::Union{Nothing,BotanicalScan}
end

# Keep the original positional constructor available for existing materials.
BotanicalMaterial(kind, pigment, roughness, relief, coat, translucency, veins, seed) =
    BotanicalMaterial(kind, pigment, roughness, relief, coat, translucency, veins, seed,
        kind === :leaf ? :pinnate : :default, 0f0, 0f0, nothing, nothing)

function _fraction(x, name)
    0 <= x <= 1 || throw(ArgumentError("`$name` must be between 0 and 1"))
    return Float32(x)
end

_srgb_channel(x) = x <= 0.0031308f0 ? 12.92f0 * x : 1.055f0 * x^(1f0 / 2.4f0) - 0.055f0
_linear_channel(x) = x <= 0.04045f0 ? x / 12.92f0 : ((x + 0.055f0) / 1.055f0)^2.4f0
_srgb(c) = RGB{N0f8}(_srgb_channel.(clamp.(c, 0f0, 1f0))...)
material_single_color(m::BotanicalMaterial) = _srgb(m.pigment)
material_to_opf_string(m::BotanicalMaterial) = material_to_opf_string(material_single_color(m))

function _linear_pigment(color)
    rgb = convert(RGB{Float32}, color)
    channels = SVector(rgb.r, rgb.g, rgb.b)
    all(x -> 0 <= x <= 1, channels) || throw(ArgumentError("Expected an sRGB colour"))
    return _linear_channel.(channels)
end

function _botanical(kind, base, color, roughness, relief, coat, translucency, veins, seed;
    pattern=:default, senescence=0, stage=0, scan=nothing, back_scan=nothing)
    all(s -> isnothing(s) || s isa BotanicalScan, (scan, back_scan)) ||
        throw(ArgumentError("Expected a BotanicalScan or nothing"))
    isnothing(color) || (base = _linear_pigment(color))
    return BotanicalMaterial(kind, base, _fraction(roughness, :roughness),
        _fraction(relief, :relief), _fraction(coat, :coat),
        _fraction(translucency, :translucency), veins, seed % UInt32, pattern,
        _fraction(senescence, :senescence), _fraction(stage, :stage), scan, back_scan)
end

# Deterministic value noise. Wrap in u so cylindrical surfaces have no
# discontinuity. Neither the global random stream nor array traversal matters.
@inline function _lattice(x, y, seed)
    a = (x % UInt32) * 0x9e3779b9 ⊻ (y % UInt32) * 0x85ebca6b ⊻ seed
    a = (a ⊻ (a >> 16)) * 0x7feb352d
    a = (a ⊻ (a >> 15)) * 0x846ca68b
    return Float32(a ⊻ (a >> 16)) * Float32(0x1p-31) - 1f0
end

@inline function _grain(u, v, nx, ny, seed)
    x, y = u * nx, v * ny
    i, j = floor(Int, x), floor(Int, y)
    a, b = x - i, y - j
    s, t = a * a * (3 - 2a), b * b * (3 - 2b)
    l, r = mod(i, nx), mod(i + 1, nx)
    lo = (1 - s) * _lattice(l, j, seed) + s * _lattice(r, j, seed)
    hi = (1 - s) * _lattice(l, j + 1, seed) + s * _lattice(r, j + 1, seed)
    return (1 - t) * lo + t * hi
end

# Compute vein colour and height in intrinsic blade coordinates. The taper
# adjusts the spacing of the curved ribs and the apparent width of the midrib.
@inline function _blade(m, u, v, noise, fine)
    y = abs(2v - 1)
    taper = sinpi(u)^0.78f0
    center = exp(-(y * taper / (0.029f0 - 0.015f0 * u))^2) * (1 - 0.5f0 * u)
    d = u - (0.055f0 * y + 0.079f0 * y^2) * taper^0.6f0 +
        0.006f0 * sin(35u + 6v) + 0.008f0 * (2v - 1)
    phase = m.veins * d + 0.12f0 * sin(9d)
    distance = abs(phase - round(phase))
    ribs = m.veins == 0 ? 0f0 :
        exp(-(distance / (0.023f0 - 0.006f0 * y))^2) * (1 - y^4) * taper
    folds = m.veins == 0 ? 0f0 : taper * sinpi(distance)^0.65f0
    edge = exp(-((1 - y) / 0.024f0)^2) * taper
    small = sin(39 * (phase + 1.8f0 * v + sin(10v - 3d))) * sin(254v - 59u)
    tint = clamp(0.015f0 + 0.75f0 * center + 0.26f0 * ribs +
        0.06f0 * edge + 0.018f0 * small + 0.007f0 * fine, 0f0, 1f0)
    green = m.pigment .* (1 .+ noise * SVector(0.39f0, 0.31f0, 0.27f0))
    albedo = (1 - tint) * green + tint * SVector(0.42f0, 0.51f0, 0.092f0)
    height = 0.4f0 * center + 0.1f0 * ribs + 0.18f0 * folds + 0.012f0 * small + 0.016f0 * fine
    return albedo, height, 0.095f0 * noise
end

@inline function _surface(m, u, v)
    seed = m.seed
    fine = _grain(u, v, 173, 93, seed ⊻ 0xbaadf00d)
    noise = 0.68f0 * _grain(u, v, 9, 5, seed) +
        0.32f0 * _grain(u, v, 32, 16, seed ⊻ 0xd1b54a35)
    if m.kind === :leaf
        return _foliage_surface(m, u, v, noise, fine)
    elseif _is_fruit_kind(m.kind)
        return _fruit_surface(m, u, v, noise, fine)
    end
    return _bark_surface(m, u, v, noise, fine)
end

function _normal_map(heights, m, scan=m.scan)
    h, w = size(heights)
    normal = Matrix{RGB{N0f8}}(undef, h, w)
    # Central differences scaled in texture space. OpenGL tangent +Y points up.
    scale = m.relief * 0.01f0
    for x in 1:w
        l = m.kind === :leaf ? max(1, x - 1) : mod1(x - 1, w)
        r = m.kind === :leaf ? min(w, x + 1) : mod1(x + 1, w)
        for y in 1:h
            du = (heights[y, r] - heights[y, l]) * (w / 2f0)
            dv = (heights[min(h, y + 1), x] - heights[max(1, y - 1), x]) * (h / 2f0)
            n = SVector(-du * scale, 2dv * scale, 1f0)
            if !isnothing(scan) && !isnothing(scan.normal) && scan.normal_weight > 0
                uv = _scan_uv(scan, m.kind, (x - 0.5f0) / w, (y - 0.5f0) / h)
                n = _blend(n / norm(n), _sample_scan(scan.normal, uv), scan.normal_weight)
            end
            normal[y, x] = RGB{N0f8}((0.5f0 .+ n * (0.5f0 / norm(n)))...)
        end
    end
    return normal
end

"""
    botanical_textures(material; resolution=512, side=:front)

Bake a deterministic set of RGB8 images in `[row, column]` order, starting at
the top left. The width is `resolution`, the height half that. `albedo` uses
sRGB. `normal` is an OpenGL tangent-space normal map. `roughness` uses the
linear green channel, with zero metallic response in blue. When a
[`BotanicalScan`](@ref) is attached, blend the supplied maps with the
procedural surface before quantizing. RayMakie and GLB use these same maps.
Request `side=:back` for the underside of a leaf. Both sides share UVs.
Without a separate back scan both calls return identical maps.
"""
function botanical_textures(m::BotanicalMaterial; resolution::Integer=512, side=:front)
    side in (:front, :back) || throw(ArgumentError("Expected :front or :back"))
    scan = side === :back && !isnothing(m.back_scan) ? m.back_scan : m.scan
    8 <= resolution <= 8192 || throw(ArgumentError("Expected a width from 8 to 8192"))
    w, h = Int(resolution), Int(resolution) ÷ 2
    heights = Matrix{Float32}(undef, h, w)
    albedo = Matrix{RGB{N0f8}}(undef, h, w)
    roughness = similar(albedo)
    for x in 1:w, y in 1:h
        u, v = (x - 0.5f0) / w, (y - 0.5f0) / h
        color, z, delta = _surface(m, u, v)
        r = clamp(m.roughness + delta, 0f0, 1f0)
        if !isnothing(scan)
            uv = _scan_uv(scan, m.kind, u, v)
            if !isnothing(scan.albedo) && scan.color_weight > 0
                sample = _sample_scan(scan.albedo, uv)
                if !isnothing(scan.reference)
                    sample = color .* (sample ./ scan.reference)
                end
                color = _blend(color, sample, scan.color_weight)
            end
            if !isnothing(scan.roughness) && scan.roughness_weight > 0
                r = _blend(r, _sample_scan(scan.roughness, uv), scan.roughness_weight)
            end
        end
        albedo[y, x] = _srgb(color)
        heights[y, x] = z
        roughness[y, x] = RGB{N0f8}(1, r, 0)
    end
    return (; albedo, normal=_normal_map(heights, m, scan), roughness)
end
