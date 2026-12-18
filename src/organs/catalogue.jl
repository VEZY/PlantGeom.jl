# These illustrations are part of PlantGeom. Historical coordinates live only
# in the optional artifact. A catalogue query never reads a mesh.
const _ORGAN_DRAWINGS = (
    ("cereal", "Cereal blade", :leaf, "Grasses", "A long blade, widest near its base."),
    ("broadleaf", "Tree leaf", :leaf, "Broadleaf trees", "A broad blade, widest at mid-length."),
    ("pinnate", "Pinnate leaf", :leaf, "", "Three leaflet pairs along a rachis and one terminal leaflet."),
    ("palmate", "Palmate leaf", :leaf, "", "Five leaflets meet at the tip of a shared petiole."),
    ("lobed", "Lobed leaf", :leaf, "", "One continuous blade. The lobes move with the midrib."),
    ("needle", "Conifer needle", :needle, "Conifers", "A narrow, tapered needle."),
    ("blossom", "Five-petalled flower", :flower, "Flowering plants", "Open corolla and receptacle."),
    ("berry", "Fleshy fruit", :fruit, "Flowering plants", "A rounded fruit with a basal attachment."),
    ("bud", "Terminal bud", :bud, "", "A tapered bud aligned with the shoot."),
)
_organ_table() = joinpath(pkgdir(@__MODULE__), "data", "amapsim.tsv")

# Validate names once. Keep the installation path out of the precompiled image.
const _HISTORICAL_NAMES = let table = _organ_table()
    Base.include_dependency(table)
    open(table) do io
        readline(io)
        names = Set{String}()
        for line in eachline(io)
            fields = split(line, '\t'; keepempty=true)
            fields[9] == "keep" && push!(names, fields[1])
        end
        names
    end
end

function _organ_artifact()
    hash = Artifacts.artifact_hash("amapsim_symbols", joinpath(pkgdir(@__MODULE__), "Artifacts.toml"))
    isnothing(hash) || !Artifacts.artifact_exists(hash) ? nothing : Artifacts.artifact_path(hash)
end

function _builtin_drawings()
    map(_ORGAN_DRAWINGS) do (name, title, organ, group, evidence)
        compound = name in ("pinnate", "palmate")
        modes = compound ? [:fixed, :parametric] :
                organ == :leaf ? [:fixed, :parametric, :mechanical] : [:fixed]
        (; name, title, organ, species=String[], group=isempty(group) ? String[] : [group],
           evidence, confidence=:illustrative, uses=String[], aliases=String[], source=:builtin,
           modes, state=:mechanical in modes ? :rest : :unknown)
    end |> collect
end

_organ_list(s) = String.(split(s, '|'; keepempty=false))

# Hand-picked guide stations in the pinned drawings. The original points
# stay in the local artifact. A traced profile is not an unloaded specimen.
const _TRACED_BLADES = ("feulit2", "feueucasal", "feumeri")
function _drawing_midrib(ref::RefMesh)
    ref.name in _TRACED_BLADES || throw(ArgumentError("No guide for $(ref.name)"))
    points = GeometryBasics.coordinates(ref.mesh)
    ids = ref.name == "feumeri" ? (3, 5, 10, 13, 16, 19, 21) : (2, 4, 6)
    guide = [(0.0, 0.0, 0.0)]
    for i in ids
        push!(guide, (points[i][1], 0.0, points[i][3]))
    end
    guide
end

# Retain the identity and provenance of each alias in the table. Grouping is
# a browsing convenience only. Loading an exact name uses its own SMB file.
function _historical_drawings()
    rows = NamedTuple[]
    groups = Dict{String,Int}()
    open(_organ_table()) do io
        readline(io)
        for line in eachline(io)
            name, organ, species, group, title, evidence, confidence, uses, decision, key =
                split(line, '\t'; keepempty=true)
            decision == "keep" || continue
            entry = (name=String(name), title=String(title), organ=Symbol(organ),
                     species=_organ_list(species), group=_organ_list(group),
                     evidence=String(evidence), confidence=Symbol(confidence),
                     uses=_organ_list(uses), aliases=String[], source=:amapsim,
                     modes=name in _TRACED_BLADES ? [:fixed, :parametric] : [:fixed],
                     state=:unknown)
            if name == key
                push!(rows, entry)
                groups[name] = length(rows)
            else
                target = rows[groups[key]]
                push!(target.aliases, name)
                union!(target.uses, entry.uses)
                union!(target.species, entry.species)
                union!(target.group, entry.group)
            end
        end
    end
    rows
end

"""
    mesh_catalogue(; historical=true, species=nothing, group=nothing, organ=nothing, mode=nothing)

List the shapes available locally. Filter by species or group (case-insensitive
substring), organ or capability. For example, `mesh_catalogue(mode=:mechanical)`
lists templates that accept a load. An illustrative shape has no species calibration.

With the optional AMAPsim artifact installed, aliases are grouped for display.
Each `uses` entry records a declared association, including uses of aliases.
Inferred labels are suggestions. A historical drawing has unknown mechanical state.
"""
function mesh_catalogue(; historical::Bool=true, species=nothing, group=nothing,
                        organ=nothing, mode=nothing)
    rows = _builtin_drawings()
    if historical && !isnothing(_organ_artifact())
        append!(rows, _historical_drawings())
    end
    matches(q, xs) = isnothing(q) || any(x -> occursin(lowercase(String(q)), lowercase(x)), xs)
    filter!(rows) do r
        matches(species, r.species) && matches(group, r.group) &&
            (isnothing(organ) || r.organ == Symbol(organ)) &&
            (isnothing(mode) || Symbol(mode) in r.modes)
    end
end

function _fixed_reference(key::String)
    if key == "needle"
        return lathe_gen_refmesh(key, 6, [0.0, 0.8, 1.0], [0.018, 0.014, 0.001];
                                 cap_ends=true, material=RGB(0.13, 0.38, 0.18))
    elseif key == "bud"
        return lathe_gen_refmesh(key, 16, [0, 0.12, 0.32, 0.6, 1], [0.04, 0.18, 0.22, 0.17, 0.005];
                                 cap_ends=true, material=RGB(0.44, 0.61, 0.14))
    elseif key == "berry"
        t = range(0.005, 0.995; length=21)
        return lathe_gen_refmesh(key, 24, 0.5 .- 0.5cospi.(t), 0.46sinpi.(t);
                                 cap_ends=true, material=RGB(0.68, 0.14, 0.10))
    elseif key == "blossom"
        return RefMesh(key, _blossom_mesh(), RGB(0.90, 0.49, 0.39))
    end

    # No path or extension supplied by the caller may escape the artifact.
    if key in _HISTORICAL_NAMES
        dir = _organ_artifact()
        if !isnothing(dir) && isfile(joinpath(dir, key * ".smb"))
            return RefMesh(key, _read_smb_mesh(read(joinpath(dir, key * ".smb"))))
        end
    end
    throw(ArgumentError("Unavailable drawing $(repr(key)). See mesh_catalogue() and the optional AMAPsim collection."))
end

"""
    reference_mesh(name; kwargs...)

Get a fresh `RefMesh` for inspection, export or manual placement. The historical
collection requires a local installation. Its SMB coordinates stay unchanged.
Use [`organ_prototype`](@ref) to place a shape on MTG nodes.

For `:cereal`, `:broadleaf` and `:lobed`, supply developed `length`, maximum `width` and
the shape parameters of [`organ_prototype`](@ref). For example,
`reference_mesh(:cereal; length=0.5, width=0.05, bend=32, twist=15)`.
This preview assumes a horizontal insertion along +X and gravity along −Z.
For `:pinnate` and `:palmate`, use `bend` and `twist` on the support and
`leaflet_bend` and `leaflet_twist` on its leaflets. All angles are in degrees.
With the optional collection, `"feumeri"` and `"feulit2"` support added
curvature using approximate midrib landmarks. With no keywords the original
coordinates are returned unchanged.
"""
function reference_mesh(name::Union{Symbol,AbstractString}; kwargs...)
    key = String(name)
    if key in ("cereal", "broadleaf", "lobed")
        return _leaf_reference(Symbol(key); kwargs...)
    elseif key in ("pinnate", "palmate")
        return _compound_reference(Symbol(key); kwargs...)
    elseif key in _TRACED_BLADES && !isempty(kwargs)
        ref = _fixed_reference(key)
        guide = get(kwargs, :midrib, _drawing_midrib(ref))
        return reference_mesh(ref; midrib=guide, kwargs...)
    end
    isempty(kwargs) || throw(ArgumentError("Fixed drawings cannot accept leaf shape parameters"))
    return _fixed_reference(key)
end
