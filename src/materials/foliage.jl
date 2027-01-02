# Illustrative pigments in linear RGB. Oil palm describes a single leaflet.
const _LEAF_PRESETS = (
    coffee=(young=SVector(0.135f0, 0.25f0, 0.023f0), mature=SVector(0.031f0, 0.126f0, 0.016f0),
        pattern=:pinnate, veins=10, roughness=0.39, relief=0.65, translucency=0.30, waxiness=0),
    cacao=(young=SVector(0.35f0, 0.102f0, 0.039f0), mature=SVector(0.025f0, 0.115f0, 0.021f0),
        pattern=:pinnate, veins=13, roughness=0.36, relief=0.74, translucency=0.26, waxiness=0.13),
    maize=(young=SVector(0.21f0, 0.40f0, 0.048f0), mature=SVector(0.077f0, 0.233f0, 0.029f0),
        pattern=:parallel, veins=9, roughness=0.54, relief=0.43, translucency=0.37, waxiness=0.03),
    maple=(young=SVector(0.22f0, 0.32f0, 0.041f0), mature=SVector(0.052f0, 0.172f0, 0.025f0),
        pattern=:palmate, veins=2, roughness=0.47, relief=0.61, translucency=0.34, waxiness=0.04),
    oil_palm=(young=SVector(0.14f0, 0.29f0, 0.046f0), mature=SVector(0.022f0, 0.101f0, 0.027f0),
        pattern=:parallel, veins=6, roughness=0.33, relief=0.69, translucency=0.21, waxiness=0.25),
)

"""
    leaf_presets()

Return the names accepted by [`leaf_material`](@ref).
"""
leaf_presets() = keys(_LEAF_PRESETS)

"""
    leaf_material(preset=:coffee; age=1, color=nothing, venation=nothing, veins=nothing,
                  roughness=nothing, relief=nothing, translucency=nothing,
                  waxiness=nothing, senescence=0, seed=0, scan=nothing, back_scan=nothing)

Choose a blade appearance with [`leaf_presets`](@ref). Coffee and cacao have
pinnate veins, maize and oil palm leaflets have parallel veins, and maple
has palmate veins. Override `venation` with `:pinnate`, `:parallel` or
`:palmate`. `veins` counts lateral ribs, longitudinal strands or fan rays
on each side of the midrib. Supply UVs with `u` increasing from base to tip
and the midrib at `v = 0.5`.

Vary `age` from young (0) to mature (1), or supply an sRGB `color` for the
base pigment. Increase `senescence` separately for patchy yellowing and
dry brown tissue. `waxiness` sets the clearcoat weight. All continuous
controls range from 0 to 1. An integer `seed` reproduces the mottling.
Pass a [`BotanicalScan`](@ref) as `scan` for the front (mesh normal) and
optionally `back_scan` for the underside. Align both to the same UV grid.
Use `reference=:mean` on a scan to retain age-dependent pigmentation.
Presets are illustrative and leave the geometry unchanged.

```julia
leaf_material(:cacao; age=0.1)
leaf_material("maize"; senescence=0.6, seed=7)
leaf_material(:maple; veins=3, waxiness=0.15)
```
"""
function leaf_material(preset::Union{Symbol,AbstractString}=:coffee; age=1, color=nothing,
    venation=nothing, veins=nothing, roughness=nothing, relief=nothing, translucency=nothing,
    waxiness=nothing, senescence=0, seed::Integer=0, scan=nothing, back_scan=nothing)
    name = Symbol(preset)
    haskey(_LEAF_PRESETS, name) ||
        throw(ArgumentError("Unknown leaf '$preset'. Choose from $(leaf_presets())"))
    spec = _LEAF_PRESETS[name]
    pattern = Symbol(something(venation, spec.pattern))
    pattern in (:pinnate, :parallel, :palmate) ||
        throw(ArgumentError("Expected :pinnate, :parallel or :palmate venation"))
    count = something(veins, spec.veins)
    count isa Integer && 0 <= count <= typemax(Int) ||
        throw(ArgumentError("`veins` must be a nonnegative integer"))
    t = _fraction(age, :age)
    pigment = (1 - t) * spec.young + t * spec.mature
    coat = _fraction(something(waxiness, spec.waxiness), :waxiness)
    return _botanical(:leaf, pigment, color, something(roughness, spec.roughness),
        something(relief, spec.relief), coat, something(translucency, spec.translucency),
        Int(count), seed; pattern, senescence, scan, back_scan)
end

# Major and minor longitudinal bundles with shallow pleats between them.
# Keep their positions relative to each margin as the blade changes width.
@inline function _parallel_veins(m, u, v)
    y = abs(2v - 1)
    mid = exp(-(y / (0.073f0 - 0.045f0 * u))^2) * (1 - 0.65f0 * u)
    m.veins == 0 && return 0.64f0 * mid, 0.41f0 * mid
    phase = m.veins * y + 0.029f0 * sin(13u + 8v) + 0.018f0 * sin(6u - 21v)
    d = phase - floor(phase) - 0.5f0
    strands = exp(-(d / 0.087f0)^2)
    fibres = exp(-((3d - round(3d)) / 0.15f0)^2)
    taper = 1 - 0.43f0 * u^3
    ribs = taper * (0.145f0 * strands + 0.052f0 * fibres)
    pleat = 0.036f0 * cospi(2d) * taper
    return 0.64f0 * mid + ribs, 0.41f0 * mid + 0.63f0 * ribs + pleat
end

# Measure distances across a tapered blade in its local frame.
# Rotate a local frame to the nearest primary ray. Its secondary veins fade
# where they meet those of the next ray.
@inline function _palmate_veins(m, u, v)
    y = abs(2v - 1) * sqrt(u * (1 - u))
    step = Float32(π / 2) / (1f0 + m.veins)
    angle = atan(y, u)
    ray = min(round(angle / step), m.veins) * step
    s, c = sincos(ray)
    along = u * c + y * s
    across = abs(y * c - u * s)
    taper = 1 - 0.64f0 * clamp(along / max(c, 0.01f0), 0f0, 1f0)
    primary = exp(-(across / (0.014f0 * taper))^2) * taper
    m.veins == 0 && return 0.68f0 * primary, 0.39f0 * primary
    sector = max(0f0, 1 - (2 * (angle - ray) / step)^4)
    phase = 9 * (along - 0.51f0 * across - 0.78f0 * across^2) +
        0.11f0 * sin(15along + 2v)
    d = phase - round(phase)
    ribs = exp(-(d / 0.04f0)^2) * sector * sinpi(u)^0.56f0
    fold = 0.059f0 * sector * sinpi(abs(d))
    return 0.68f0 * primary + 0.25f0 * ribs, 0.39f0 * primary + 0.13f0 * ribs + fold
end

@inline function _foliage_surface(m, u, v, noise, fine)
    if m.pattern === :pinnate
        albedo, height, delta = _blade(m, u, v, noise, fine)
    else
        tint, ridge = m.pattern === :parallel ? _parallel_veins(m, u, v) : _palmate_veins(m, u, v)
        green = m.pigment .* (1 .+ noise * SVector(0.33f0, 0.27f0, 0.24f0))
        albedo = (1 - tint) * green + tint * SVector(0.47f0, 0.54f0, 0.135f0)
        height = ridge + 0.013f0 * fine
        delta = 0.087f0 * noise
    end
    s = m.senescence
    iszero(s) && return albedo, height, delta

    # The tip and margins yellow earlier. Local variation peaks during the
    # transition. Preserve the lighter vein pattern as the blade dries out.
    offset = 0.13f0 * (u - 0.5f0) + 0.09f0 * (2v - 1)^4 + 0.18f0 * noise + 0.02f0 * fine
    stage = clamp(s + 2.8f0 * s * (1 - s) * offset, 0f0, 1f0)
    yellow = clamp(stage / 0.65f0, 0f0, 1f0)
    dry = clamp((stage - 0.53f0) / 0.47f0, 0f0, 1f0)
    light = 0.8f0 + 0.91f0 * albedo[2] + 0.13f0 * noise + 0.04f0 * fine
    old = (1 - dry) * SVector(0.54f0, 0.355f0, 0.033f0) + dry * SVector(0.21f0, 0.071f0, 0.018f0)
    return (1 - yellow) * albedo + yellow * light * old, height, delta + 0.19f0 * stage
end
