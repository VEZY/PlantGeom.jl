# Illustrative linear RGB pigments. All the patterns share the same bark UVs.
const _BARK_PRESETS = (
    generic=(pigment=SVector(0.13f0, 0.072f0, 0.025f0), roughness=0.60f0, relief=0.75f0),
    birch=(pigment=SVector(0.72f0, 0.68f0, 0.58f0), roughness=0.55f0, relief=0.38f0),
    oak=(pigment=SVector(0.185f0, 0.124f0, 0.073f0), roughness=0.83f0, relief=0.93f0),
    pine=(pigment=SVector(0.26f0, 0.089f0, 0.035f0), roughness=0.76f0, relief=0.82f0),
    eucalyptus=(pigment=SVector(0.52f0, 0.46f0, 0.36f0), roughness=0.52f0, relief=0.39f0),
    oil_palm=(pigment=SVector(0.27f0, 0.158f0, 0.069f0), roughness=0.79f0, relief=0.94f0),
)

"""
    bark_presets()

Return the preset names accepted by [`bark_material`](@ref).
"""
bark_presets() = keys(_BARK_PRESETS)

"""
    bark_material(preset=:generic; color=nothing, roughness=nothing, relief=nothing,
                  pattern=nothing, seed=0, scan=nothing)

Choose longitudinal grain (`:generic`), horizontal lenticels (`:birch`), deep
furrows (`:oak`), scaly plates (`:pine`), peeling patches (`:eucalyptus`) or
staggered leaf scars (`:oil_palm`). Texture coordinate u wraps around the stem
and v follows its length. These patterns affect shading only.

Use an sRGB `color` for the base pigment. Adjust `roughness` and `relief` from
0 to 1. Set `pattern` to another preset name to borrow its surface structure
while retaining the other settings. Use `seed` to vary individual stems.
Pass a [`BotanicalScan`](@ref) as `scan` to blend in measured surface maps.

```julia
bark_material(:birch; seed=3)
bark_material(:pine; pattern=:oak, relief=0.55)
```
"""
function bark_material(preset::Union{Symbol,AbstractString}=:generic; color=nothing,
    roughness=nothing, relief=nothing, pattern=nothing, seed::Integer=0, scan=nothing)
    name = Symbol(preset)
    haskey(_BARK_PRESETS, name) ||
        throw(ArgumentError("Unknown bark '$preset'. Choose from $(bark_presets())"))
    spec = _BARK_PRESETS[name]
    motif = isnothing(pattern) ? name : Symbol(pattern)
    motif === :generic && (motif = :default)
    motif === :default || haskey(_BARK_PRESETS, motif) ||
        throw(ArgumentError("Unknown bark pattern '$pattern'. Choose from $(bark_presets())"))
    return _botanical(:bark, spec.pigment, color, something(roughness, spec.roughness),
        something(relief, spec.relief), 0, 0, 0, seed; pattern=motif, scan)
end

@inline _bark_band(d, width) = exp(-(d / width)^2)

@inline function _bark_step(a, b, d)
    t = clamp((d - a) / (b - a), 0f0, 1f0)
    return t * t * (3 - 2t)
end

# Thin slits with a small raised lip on a background of papery ribbons.
@inline function _birch_surface(m, u, v, noise, fine)
    y = (v + 0.009f0 * noise + 0.0015f0 * fine) * 23
    j = floor(Int, y)
    x = 7u + _lattice(0, j, m.seed)
    i = floor(Int, x)
    a = _lattice(mod(i, 7), j, m.seed ⊻ 0xb7e15163)
    b = _lattice(mod(i, 7), j, m.seed ⊻ 0x243f6a88)
    dx = x - i - 0.5f0 - 0.12f0 * b
    dy = y - j - 0.5f0 - 0.24f0 * a
    span = 1 - _bark_step(0.55f0, 1f0, abs(dx) / (0.18f0 + 0.13f0 * a))
    slit = span * _bark_band(dy, 0.068f0 + 0.031f0 * b)
    lip = span * _bark_band(dy - 0.088f0, 0.055f0)
    paper = _grain(u, y / 23, 5, 65, m.seed)
    base = 0.94f0 + 0.13f0 * paper + 0.17f0 * noise + 0.06f0 * fine
    tone = base * (1 - 0.87f0 * slit)^2 + 0.16f0 * lip
    height = 0.047f0 * paper + 0.018f0 * fine - 0.28f0 * slit + 0.13f0 * lip
    return m.pigment * tone, height, 0.16f0 * slit - 0.06f0 * paper
end

# Distance gap between the two closest jittered cell centres. A small gap
# marks a shared boundary. Wrap the random offsets, keeping distances local.
@inline function _bark_cells(u, v, nx, ny, seed)
    x, y = u * nx, v * ny
    i, j = floor(Int, x), floor(Int, y)
    near, second, tint = Inf32, Inf32, 0f0
    for row in j-1:j+1, col in i-1:i+1
        k = mod(col, nx)
        dx = x - col - 0.5f0 - 0.31f0 * _lattice(k, row, seed)
        dy = y - row - 0.5f0 - 0.31f0 * _lattice(k, row, seed ⊻ 0xab183f21)
        d = dx^2 + dy^2
        if d < near
            second, near = near, d
            tint = _lattice(k, row, seed ⊻ 0x91e10da5)
        else
            second = min(second, d)
        end
    end
    return sqrt(second) - sqrt(near), tint
end

function _oak_surface(m, u, v, noise, fine)
    wave = _grain(u, v, 6, 2, m.seed ⊻ 0x19ed4601)
    x = u + 0.027f0 * wave + 0.009f0 * noise + 0.0012f0 * fine
    edge, tint = _bark_cells(x, v + 0.026f0 * noise, 19, 3, m.seed)
    grain = _grain(x, v, 63, 8, m.seed)
    ridge = 1 - _bark_band(edge, 0.17f0)
    split = _bark_band(grain, 0.10f0) * (0.52f0 + 0.41f0 * noise)
    tone = 0.12f0 + ridge * (0.98f0 + 0.28f0 * tint + 0.33f0 * grain - 0.7f0 * split)
    height = 0.58f0 * ridge - 0.21f0 * split + 0.17f0 * grain + 0.06f0 * fine
    return m.pigment * (tone + 0.09f0 * fine), height, 0.11f0 * (1 - ridge) - 0.09f0 * grain
end

function _pine_surface(m, u, v, noise, fine)
    fissure = _grain(u, v, 54, 18, m.seed ⊻ 0x71b42506)
    x = u + 0.036f0 * noise + 0.008f0 * fissure + 0.003f0 * fine
    y = v + 0.058f0 * _grain(u, v, 8, 4, m.seed ⊻ 0xf39744a2) + 0.009f0 * fine
    edge, tint = _bark_cells(x, y, 16, 5, m.seed)
    small, flake = _bark_cells(x, y, 39, 13, m.seed ⊻ 0x88af14e0)
    plate = _bark_step(0f0, 0.17f0 + 0.1f0 * noise, edge)
    rim = _bark_band(edge - 0.18f0, 0.075f0)
    scale = _bark_step(0f0, 0.19f0, small)
    tone = 0.12f0 + plate * (0.51f0 + 0.36f0 * tint + 0.25f0 * fissure +
        0.12f0 * fine + scale * (0.36f0 + 0.23f0 * flake))
    height = 0.42f0 * plate + 0.12f0 * rim + 0.14f0 * scale + 0.11f0 * fine
    color = m.pigment .* (tone .+ rim * SVector(0.20f0, 0.35f0, 0.52f0))
    return color, height, 0.08f0 * (1 - plate) - 0.085f0 * scale + 0.045f0 * fine
end

# Colour and lift change at the same two peeling fronts.
function _eucalyptus_surface(m, u, v, noise, fine)
    x = u + 0.015f0 * noise + 0.0015f0 * fine
    patches = 0.69f0 * _grain(x, v, 8, 2, m.seed) +
        0.24f0 * _grain(x, v, 17, 5, m.seed ⊻ 0x7af23010) + 0.07f0 * noise
    old = 1 - _bark_step(-0.19f0, -0.15f0, patches)
    fresh = _bark_step(0.12f0, 0.155f0, patches)
    curl = _bark_band(patches + 0.19f0, 0.031f0) + _bark_band(patches - 0.12f0, 0.023f0)
    tone = (0.75f0 + 0.12f0 * noise + 0.045f0 * fine) .-
        old * SVector(0.23f0, 0.38f0, 0.53f0) .+
        fresh * SVector(0.38f0, 0.46f0, 0.37f0)
    height = 0.16f0 * (old - fresh) + 0.23f0 * curl + 0.026f0 * fine
    return m.pigment .* (tone .+ 0.16f0 * curl), height, 0.14f0 * old - 0.07f0 * fresh
end

# Two families of helices bound each leaf scar. Advancing one turn adds
# (5, 8) to the cell indices, leaving the seed for that scar unchanged.
function _oil_palm_surface(m, u, v, noise, fine)
    a = 5u + 4v + 0.09f0 * noise + 0.018f0 * fine
    b = 8u - 4v + 0.03f0 * noise + 0.021f0 * fine
    i, j = round(Int, a), round(Int, b)
    x, y = (a - i) + (b - j), (a - i) - (b - j)
    tint = _lattice(8i - 5j, 0, m.seed)
    fibers = _grain(u, v, 114, 13, m.seed)
    d = abs(x) + abs(y) + 0.09f0 * y + 0.035f0 * fibers
    shield = 1 - _bark_step(0.64f0, 0.85f0, d)
    rim = shield * _bark_band(d - 0.61f0, 0.095f0)
    scar = shield * _bark_band(y - 0.14f0 + 0.7f0 * x^2, 0.112f0)
    tone = 0.23f0 + shield * (0.73f0 + 0.29f0 * tint) + 0.36f0 * rim - 0.50f0 * scar
    height = 0.47f0 * shield + 0.21f0 * rim - 0.15f0 * scar + 0.074f0 * fibers
    color = m.pigment * (tone * (1 + 0.37f0 * fibers) + 0.09f0 * fine)
    return color, height, 0.13f0 * (1 - shield) - 0.082f0 * fibers
end

function _bark_surface(m, u, v, noise, fine)
    if m.pattern === :default
        # Preserve the original longitudinal grain, including Float32 rounding.
        seed = m.seed
        x = u + 0.012f0 * noise
        grain = 0.62f0 * _grain(x, v, 22, 4, seed) +
            0.38f0 * _grain(x, v, 81, 11, seed ⊻ 0x21f0aaad)
        tone = 1 + 0.8f0 * grain + 0.25f0 * fine
        color = m.pigment * tone^2
        return color, 0.34f0 * grain + 0.075f0 * fine, -0.12f0 * grain
    end
    u = mod(u, 1f0)
    m.pattern === :birch && return _birch_surface(m, u, v, noise, fine)
    m.pattern === :oak && return _oak_surface(m, u, v, noise, fine)
    m.pattern === :pine && return _pine_surface(m, u, v, noise, fine)
    m.pattern === :eucalyptus && return _eucalyptus_surface(m, u, v, noise, fine)
    m.pattern === :oil_palm && return _oil_palm_surface(m, u, v, noise, fine)
    throw(ArgumentError("Unknown bark pattern $(m.pattern)"))
end
