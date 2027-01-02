# Illustrative pigments in linear RGB, from unripe to ripe.
const _FRUIT_PRESETS = (
    coffee=(;
        pigments=(SVector(0.080f0, 0.19f0, 0.007f0), SVector(0.48f0, 0.16f0, 0.008f0),
            SVector(0.46f0, 0.007f0, 0.008f0)),
        roughness=0.32f0, relief=0.35f0, coat=0.14f0),
    blueberry=(;
        pigments=(SVector(0.17f0, 0.32f0, 0.067f0), SVector(0.37f0, 0.075f0, 0.13f0),
            SVector(0.043f0, 0.073f0, 0.16f0)),
        roughness=0.68f0, relief=0.18f0, coat=0f0),
    orange=(;
        pigments=(SVector(0.056f0, 0.21f0, 0.009f0), SVector(0.63f0, 0.43f0, 0.014f0),
            SVector(0.92f0, 0.195f0, 0.004f0)),
        roughness=0.46f0, relief=0.88f0, coat=0.08f0),
    apple=(;
        pigments=(SVector(0.11f0, 0.29f0, 0.015f0), SVector(0.61f0, 0.31f0, 0.038f0),
            SVector(0.49f0, 0.016f0, 0.012f0)),
        roughness=0.37f0, relief=0.28f0, coat=0.19f0),
    banana=(;
        pigments=(SVector(0.065f0, 0.19f0, 0.009f0), SVector(0.53f0, 0.58f0, 0.045f0),
            SVector(0.91f0, 0.60f0, 0.027f0)),
        roughness=0.54f0, relief=0.47f0, coat=0.04f0),
    mango=(;
        pigments=(SVector(0.066f0, 0.18f0, 0.018f0), SVector(0.42f0, 0.36f0, 0.027f0),
            SVector(0.87f0, 0.34f0, 0.012f0)),
        roughness=0.42f0, relief=0.34f0, coat=0.09f0),
    cacao=(;
        pigments=(SVector(0.035f0, 0.15f0, 0.017f0), SVector(0.34f0, 0.26f0, 0.014f0),
            SVector(0.80f0, 0.27f0, 0.011f0)),
        roughness=0.59f0, relief=0.91f0, coat=0.03f0),
    oil_palm=(;
        pigments=(SVector(0.027f0, 0.009f0, 0.023f0), SVector(0.28f0, 0.022f0, 0.004f0),
            SVector(0.76f0, 0.095f0, 0.003f0)),
        roughness=0.29f0, relief=0.24f0, coat=0.22f0),
)

"""
    fruit_presets()

Return the names accepted by [`fruit_material`](@ref).
"""
fruit_presets() = keys(_FRUIT_PRESETS)

_is_fruit_kind(kind) = kind in (:cherry, :fruit) || haskey(_FRUIT_PRESETS, kind)

function _fruit_palette(palette)
    (palette isa Tuple || palette isa AbstractVector) && length(palette) >= 2 &&
        all(c -> c isa Colorant, palette) ||
        throw(ArgumentError("Expected a tuple or vector of at least two colours"))
    return map(_linear_pigment, palette)
end

function _fruit_pigment(stops, ripeness)
    # Linear basis functions on equally spaced stops. With three stops this
    # keeps the original coffee recipe's Float32 weights, including roundoff.
    x = ripeness * (length(stops) - 1)
    i = min(floor(Int, x), length(stops) - 2)
    a = 1 - abs(x - i)
    b = 1 - abs(x - (i + 1))
    return a * stops[firstindex(stops) + i] + b * stops[firstindex(stops) + i + 1]
end

"""
    fruit_material(preset=:coffee; ripeness=1, palette=nothing, color=nothing,
                   pattern=nothing, roughness=nothing, relief=nothing, coat=nothing,
                   seed=0, scan=nothing)

Choose a skin with [`fruit_presets`](@ref). Use `:coffee` for a glossy cherry,
`:blueberry` for a waxy bloom, `:orange` for a dimpled rind, `:apple` for
streaks and lenticels, `:banana` for a freckled peel, `:mango` for a red
blush, `:cacao` for furrows or `:oil_palm` for a dark tip at v = 1.

Each preset supplies defaults for `roughness`, `relief` and `coat`, all
adjustable from 0 to 1. Set `pattern` to another preset name to borrow its
markings and microrelief. Both names can be symbols or strings. The patterns
wrap around the fruit in u. Pass a [`BotanicalScan`](@ref) as `scan` to blend
in measured texture maps.

Set `ripeness` from 0 (unripe) to 1 (ripe). Supply a tuple or vector of at
least two sRGB colours as `palette` to replace the preset pigments. Colours
are evenly spaced in ripeness and interpolated in linear RGB. For a fixed
pigment and mature markings, use `color` alone. The mesh and the MTG remain unchanged.

```julia
using Colors
fruit_material(:blueberry; ripeness=0.8)
fruit_material(:orange; palette=[colorant"green", colorant"gold"], ripeness=0.6)
fruit_material(:apple; pattern=:mango, ripeness=0.9)
```
"""
function fruit_material(preset::Union{Symbol,AbstractString}=:coffee; ripeness=1,
    palette=nothing, color=nothing, roughness=nothing, relief=nothing, coat=nothing,
    seed::Integer=0, pattern=nothing, scan=nothing)
    name = Symbol(preset)
    haskey(_FRUIT_PRESETS, name) ||
        throw(ArgumentError("Unknown fruit '$preset'. Choose from $(fruit_presets())"))
    isnothing(color) || isnothing(palette) ||
        throw(ArgumentError("Choose either a fixed color or a ripening palette"))
    skin = Symbol(something(pattern, name))
    skin === :coffee && (skin = :default)
    skin === :default || haskey(_FRUIT_PRESETS, skin) ||
        throw(ArgumentError("Unknown fruit pattern '$pattern'. Choose from $(fruit_presets())"))
    spec = _FRUIT_PRESETS[name]
    stops = isnothing(palette) ? spec.pigments : _fruit_palette(palette)
    t = _fraction(ripeness, :ripeness)
    pigment = _fruit_pigment(stops, t)
    stage = skin in (:banana, :mango, :oil_palm) ? (isnothing(color) ? t : 1f0) : 0f0
    # Preserve the original material kind and exported node names for coffee.
    kind = !isnothing(palette) ? :fruit : name === :coffee ? :cherry : name
    return _botanical(kind, pigment, color, something(roughness, spec.roughness),
        something(relief, spec.relief), something(coat, spec.coat), 0, 0, seed;
        pattern=skin, stage, scan)
end

"""
    cherry_material(; kwargs...)

Equivalent to [`fruit_material(:coffee; kwargs...)`](@ref fruit_material).
The coffee cherry turns from green through amber to red.
"""
cherry_material(; kwargs...) = fruit_material(:coffee; kwargs...)

# Offset each row and thin the spots independently of size. The distance
# from a spot to the cell edge bounds its jitter, including at the seam.
@inline function _fruit_spot(u, v, nx, ny, seed, density=1f0)
    x, y = u * nx, v * ny
    j = floor(Int, y)
    x += _lattice(0, j, seed ⊻ 0x5ff42c17)
    i = floor(Int, x)
    k = mod(i, nx)
    _lattice(k, j, seed ⊻ 0x4ab79fc9) > 2density - 1 && return 0f0
    radius = 0.16f0 + 0.095f0 * _lattice(k, j, seed ⊻ 0x89ae52f1)
    jitter = 0.5f0 - radius
    dx = x - i - 0.5f0 - jitter * _lattice(k, j, seed)
    dy = y - j - 0.5f0 - jitter * _lattice(k, j, seed ⊻ 0x6e624eb7)
    return max(0f0, 1 - (dx^2 + dy^2) / radius^2)^2
end

function _fruit_surface(m, u, v, noise, fine)
    p = m.pigment
    seed = m.seed
    u -= floor(u)
    if m.pattern === :blueberry
        # A patchy, pale wax deposit dulls the underlying dark skin.
        bloom = clamp(0.58f0 - 0.63f0 * noise + 0.19f0 * fine, 0f0, 1f0)
        color = p * (0.47f0 + 0.46f0 * bloom) + bloom^2 * SVector(0.059f0, 0.07f0, 0.08f0)
        return color, 0.14f0 * bloom + 0.019f0 * fine, 0.30f0 * (bloom - 0.5f0)
    elseif m.pattern === :orange
        pit = _fruit_spot(u, v, 59, 30, seed)
        color = p * (1 + 0.16f0 * noise + 0.095f0 * fine - 0.30f0 * pit)
        height = 0.055f0 * fine + 0.07f0 * noise - 0.19f0 * pit
        return color, height, 0.12f0 * pit + 0.055f0 * fine
    elseif m.pattern === :apple
        streak = _grain(u, v, 63, 5, seed)
        spot = 0.53f0 * _fruit_spot(u, v, 60, 30, seed, 0.48f0)
        skin = p .* (1 .+ streak * SVector(0.21f0, 0.64f0, 0.26f0)) * (1 + 0.25f0 * noise)
        color = (1 - spot) * skin + spot * SVector(0.81f0, 0.58f0, 0.22f0)
        height = 0.05f0 * streak + 0.027f0 * fine - 0.07f0 * spot
        return color, height, 0.12f0 * spot + 0.04f0 * noise
    elseif m.pattern === :banana
        ridge = cospi(10u + 0.14f0 * noise)
        freckle = _fruit_spot(u, v, 31, 17, seed, 0.53f0) * clamp(3f0 * m.stage - 2, 0f0, 1f0)
        skin = p * (1 + 0.1f0 * ridge + 0.12f0 * noise - 0.45f0 * (2v - 1)^8)
        color = (1 - freckle) * skin + freckle * SVector(0.06f0, 0.018f0, 0.005f0)
        height = 0.12f0 * ridge + 0.018f0 * fine - 0.08f0 * freckle
        return color, height, 0.19f0 * freckle + 0.04f0 * noise
    elseif m.pattern === :mango
        sun = cospi(2u + _lattice(3, 1, seed))
        blush = m.stage^2 * clamp(0.63f0 * sun + 0.66f0 * v + 0.36f0 * noise, 0f0, 1f0)
        skin = (1 - blush) * p + blush * SVector(0.46f0, 0.017f0, 0.012f0)
        spot = _fruit_spot(u, v, 58, 28, seed, 0.64f0)
        color = skin * (1 + 0.22f0 * noise) + spot * SVector(0.23f0, 0.19f0, 0.063f0)
        return color, 0.042f0 * fine - 0.038f0 * spot, 0.08f0 * noise + 0.06f0 * spot
    elseif m.pattern === :cacao
        # Ten longitudinal furrows, alternating between deep and shallow.
        rib = cospi(10u + 0.095f0 * noise)
        groove = rib^10 * (0.76f0 + 0.24f0 * rib)
        color = p * (1 + 0.23f0 * noise + 0.1f0 * fine - 0.44f0 * groove)
        height = 0.07f0 * noise + 0.047f0 * fine - 0.36f0 * groove
        return color, height, 0.09f0 * groove + 0.046f0 * fine
    elseif m.pattern === :oil_palm
        # The dark distal area recedes as the fruit ripens.
        cap = clamp(6f0 * (v + 0.095f0 * noise - 0.42f0 - 0.23f0 * m.stage), 0f0, 1f0)
        fiber = _grain(u, v, 88, 7, seed)
        skin = p * (1 + 0.25f0 * noise + 0.14f0 * fiber)
        color = (1 - cap) * skin + cap * SVector(0.021f0, 0.004f0, 0.011f0)
        return color, 0.054f0 * fiber + 0.022f0 * fine, 0.04f0 * fiber + 0.025f0 * cap
    end
    wax = noise + 0.15f0 * fine
    color = m.pigment .* (1 .+ wax * SVector(0.34f0, 0.44f0, 0.29f0))
    return color, 0.18f0 * noise + 0.053f0 * fine, 0.038f0 * wax
end
