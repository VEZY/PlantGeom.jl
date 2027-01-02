# glTF 2.0 embeds these RGB8 maps as PNGs. Only zlib, bundled with Julia, is
# needed. PNG lengths and checksums are big-endian, GLB words are little-endian.
function _png_chunk!(io, tag, data)
    crc(bytes, initial=0) = ccall((:crc32, Zlib_jll.libz), Culong,
        (Culong, Ptr{UInt8}, Cuint), initial, bytes, length(bytes))
    checksum = crc(codeunits(tag))
    isempty(data) || (checksum = crc(data, checksum))
    write(io, hton(UInt32(length(data))), tag, data, hton(UInt32(checksum)))
end

function _glb_png(image::AbstractMatrix{RGB{N0f8}})
    h, w = size(image)
    # Sub filter, scanning from the top left in increasing u.
    raw = Vector{UInt8}(undef, h * (1 + 3w))
    i = 1
    for y in 1:h
        raw[i] = 0x01
        i += 1
        prev = RGB{N0f8}(0, 0, 0)
        for x in 1:w
            c = image[y, x]
            raw[i] = reinterpret(UInt8, c.r) - reinterpret(UInt8, prev.r)
            raw[i+1] = reinterpret(UInt8, c.g) - reinterpret(UInt8, prev.g)
            raw[i+2] = reinterpret(UInt8, c.b) - reinterpret(UInt8, prev.b)
            prev = c
            i += 3
        end
    end
    bound = ccall((:compressBound, Zlib_jll.libz), Culong, (Culong,), length(raw))
    compressed = Vector{UInt8}(undef, bound)
    len = Ref(bound)
    status = ccall((:compress, Zlib_jll.libz), Cint,
        (Ptr{UInt8}, Ref{Culong}, Ptr{UInt8}, Culong), compressed, len, raw, length(raw))
    status == 0 || error("zlib compression failed with status $status")
    resize!(compressed, len[])
    io = IOBuffer()
    write(io, UInt8[137, 80, 78, 71, 13, 10, 26, 10])
    header = IOBuffer()
    write(header, hton(UInt32(w)), hton(UInt32(h)), UInt8[8, 2, 0, 0, 0])
    _png_chunk!(io, "IHDR", take!(header))
    _png_chunk!(io, "IDAT", compressed)
    _png_chunk!(io, "IEND", UInt8[])
    return take!(io)
end

Base.@kwdef struct _GLB
    bin::IOBuffer = IOBuffer()
    views::Vector{NamedTuple} = NamedTuple[]
    accessors::Vector{NamedTuple} = NamedTuple[]
    images::Vector{NamedTuple} = NamedTuple[]
    samplers::Vector{NamedTuple} = NamedTuple[]
    textures::Vector{NamedTuple} = NamedTuple[]
    materials::Vector{NamedTuple} = NamedTuple[]
    image_ids::Dict{Vector{UInt8},Int} = Dict{Vector{UInt8},Int}()
    material_ids::Dict{Tuple{BotanicalMaterial,Symbol},Int} =
        Dict{Tuple{BotanicalMaterial,Symbol},Int}()
    extensions::Set{String} = Set{String}()
end

# glTF indices start at zero. Padding belongs to the buffer, outside each view.
function _glb_view!(g, data; kwargs...)
    offset = position(g.bin)
    len = write(g.bin, data)
    write(g.bin, zeros(UInt8, mod(-len, 4)))
    push!(g.views, (; buffer=0, byteOffset=offset, byteLength=len, kwargs...))
    return length(g.views) - 1
end

function _glb_texture!(g, pixels, sampler)
    png = _glb_png(pixels)
    source = get!(g.image_ids, png) do
        view = _glb_view!(g, png)
        push!(g.images, (bufferView=view, mimeType="image/png"))
        length(g.images) - 1
    end
    texture = (; source, sampler)
    id = findfirst(==(texture), g.textures)
    isnothing(id) && (id = length(push!(g.textures, texture)))
    return (index=id - 1,)
end

function _glb_material!(g, mat, resolution, side)
    return get!(g.material_ids, (mat, side)) do
        # Clamp the blade. Round organs can cross the seam in u.
        wrap = (wrapS=mat.kind == :leaf ? 33071 : 10497, wrapT=33071)
        sampler = findfirst(==(wrap), g.samplers)
        isnothing(sampler) && (sampler = length(push!(g.samplers, wrap)))
        maps = botanical_textures(mat; resolution, side)
        color = _glb_texture!(g, maps.albedo, sampler - 1)
        normal = _glb_texture!(g, maps.normal, sampler - 1)
        roughness = _glb_texture!(g, maps.roughness, sampler - 1)
        pbr = (baseColorTexture=color, metallicFactor=0, metallicRoughnessTexture=roughness)
        ext = Dict{String,Any}()
        if mat.coat > 0
            ext["KHR_materials_clearcoat"] = (
                clearcoatFactor=mat.coat, clearcoatRoughnessFactor=0.25,
                clearcoatNormalTexture=normal,
            )
        end
        if mat.translucency > 0
            ext["KHR_materials_diffuse_transmission"] = (
                diffuseTransmissionFactor=mat.translucency, diffuseTransmissionColorTexture=color,
            )
        end
        union!(g.extensions, keys(ext))
        doubleSided = isnothing(mat.back_scan)
        label = doubleSided ? string(mat.kind) : "$(mat.kind)-$side"
        name = "$label-$(length(g.materials) + 1)"
        entry = (; name, doubleSided, pbrMetallicRoughness=pbr, normalTexture=normal)
        push!(g.materials, isempty(ext) ? entry : merge(entry, (extensions=ext,)))
        length(g.materials) - 1
    end
end

_glb_yup(p) = SVector{3,Float64}(p[1], p[3], -p[2])

# Build a tangent frame in the rotated coordinates. Average the UV derivatives
# over incident faces and orthogonalize against the supplied smooth normal.
function _glb_tangents(points, normals, uv, faces)
    du = zeros(SVector{3,Float64}, length(points))
    dv = zero(du)
    for f in faces
        i, j, k = face3(f)
        a, b = points[j] - points[i], points[k] - points[i]
        u, v = uv[j] - uv[i]
        s, t = uv[k] - uv[i]
        determinant = u * t - s * v
        iszero(determinant) && continue
        for index in (i, j, k)
            du[index] += (t * a - v * b) / determinant
            dv[index] += (u * b - s * a) / determinant
        end
    end
    return map(eachindex(points)) do i
        n = normals[i]
        tangent = cross(cross(n, du[i]), n)
        if norm(tangent) <= eps(Float64) * max(1, norm(du[i]))
            # A pole or degenerate UV triangle still needs a finite unit vector.
            tangent = first(_frame_from_tangent(n, SVector(0.0, 0.0, 1.0)))
        end
        unit = tangent / norm(tangent)
        # glTF normal maps use +Y up, while texture v increases downwards.
        sign = dot(cross(n, unit), dv[i]) > 0 ? -1.0 : 1.0
        SVector(unit..., sign)
    end
end

function _glb_attribute!(g, values::AbstractVector{SVector{N,T}}; bounds=false) where {N,T}
    floats = SVector{N,Float32}.(values)
    all(v -> all(isfinite, v), floats) || throw(ArgumentError("Non-finite GLB attribute"))
    words = htol.(reinterpret(UInt32, floats))
    view = _glb_view!(g, words; target=34962)
    entry = (bufferView=view, componentType=5126, count=length(values), type="VEC$N")
    if bounds
        lo = ntuple(i -> minimum(v -> v[i], floats), N)
        hi = ntuple(i -> maximum(v -> v[i], floats), N)
        entry = merge(entry, (min=lo, max=hi))
    end
    push!(g.accessors, entry)
    return length(g.accessors) - 1
end

function _glb_indices!(g, faces, nv, ::Type{T}; flip=false) where {T}
    indices = Vector{T}(undef, 3 * length(faces))
    i = 1
    for f in faces
        length(f) == 3 || throw(ArgumentError("Expected triangle faces"))
        a, b, c = face3(f)
        for j in (flip ? (a, c, b) : (a, b, c))
            1 <= j <= nv || throw(ArgumentError("Invalid vertex index $j"))
            indices[i] = htol(T(j - 1))
            i += 1
        end
    end
    view = _glb_view!(g, indices; target=34963)
    component = T === UInt16 ? 5123 : 5125
    push!(g.accessors, (bufferView=view, componentType=component, count=length(indices),
        type="SCALAR"))
    return length(g.accessors) - 1
end

function _glb_mesh!(g, mesh, material, scale, back_material)
    points = [scale * _glb_yup(p) for p in GeometryBasics.coordinates(mesh)]
    faces = GeometryBasics.faces(mesh)
    isempty(faces) && throw(ArgumentError("Cannot export an empty mesh"))
    normals = [v / norm(v) for v in _glb_yup.(mesh.normal)]
    uv = SVector{2,Float64}.(mesh.uv)
    nv = length(points)
    nv == length(normals) == length(uv) || throw(ArgumentError("Invalid attribute count"))
    index_type = nv <= typemax(UInt16) ? UInt16 : UInt32
    indices = _glb_indices!(g, faces, nv, index_type)
    tangents = _glb_tangents(points, normals, uv, faces)
    attributes = (
        POSITION=_glb_attribute!(g, points; bounds=true),
        NORMAL=_glb_attribute!(g, normals),
        TEXCOORD_0=_glb_attribute!(g, uv),
        TANGENT=_glb_attribute!(g, tangents),
    )
    primitives = [(; attributes, indices, material)]
    if !isnothing(back_material)
        # A single surface in the source. Share position and UV accessors,
        # reverse the winding and retain the same +u and -v tangent axes.
        back_indices = _glb_indices!(g, faces, nv, index_type; flip=true)
        back_tangents = [SVector(t[1], t[2], t[3], -t[4]) for t in tangents]
        back_attributes = merge(attributes, (
            NORMAL=_glb_attribute!(g, -normals),
            TANGENT=_glb_attribute!(g, back_tangents),
        ))
        push!(primitives, (attributes=back_attributes, indices=back_indices,
            material=back_material))
    end
    return (; primitives)
end

"""
    write_glb(path, parts; resolution=512, meters_per_unit=1, owners=nothing)
    write_glb(path, mtg; materials=:auto, resolution=512, meters_per_unit=1, kwargs...)
    write_glb(path, scene::SceneGeometry; materials=:auto, resolution=512, kwargs...)

Write a self-contained glTF 2.0 binary for Blender and return `path`. Each
[`BotanicalMesh`](@ref) becomes a separate node with its original integer ID in
`extras.plantgeom_id`. Coordinates are converted from Z-up to Y-up in metres
and stored as Float32. Use `meters_per_unit=0.01` for centimetres.
With a prepared scene, the current MTG supplies geometry and the scene supplies
units and [`source_owners`](@ref). For a vector, supply an optional dictionary
of node IDs to [`SourceOwnerKey`](@ref) values as `owners`. Both source IDs
are then included in each matching node's extras.
For an MTG or a prepared scene, additional keywords such as `materials` and
`filter_fun` go to [`botanical_meshes`](@ref). A scene supplies its own length unit.

The file includes UVs, smooth normals, tangents and embedded colour, normal and
roughness maps. Identical materials share textures. For large scenes, reuse a
small palette to limit the number of unique maps. Coat and diffuse transmission
use optional glTF extensions. Readers without these extensions retain the base
opaque PBR material.

With a leaf `back_scan`, the node contains two coincident single-sided
primitives with opposite winding and shared positions and UVs. These need a
renderer that honours backface culling. Blender render engines that ignore
culling can show overlapping faces. For those engines, use one surface and
select the two materials with the Geometry node's Backfacing output. Without
`back_scan`, one double-sided primitive displays the same maps on both sides.
"""
function write_glb(path::AbstractString, parts::AbstractVector{<:BotanicalMesh};
    resolution=512, meters_per_unit=1, owners=nothing)
    isempty(parts) && throw(ArgumentError("Expected at least one botanical mesh"))
    scale = Float64(meters_per_unit)
    isfinite(scale) && scale > 0 || throw(ArgumentError("Invalid meters_per_unit"))
    g = _GLB()
    nodes, meshes = NamedTuple[], NamedTuple[]
    for part in parts
        material = _glb_material!(g, part.material, resolution, :front)
        back_material = isnothing(part.material.back_scan) ? nothing :
            _glb_material!(g, part.material, resolution, :back)
        name = "$(part.material.kind)-$(part.id)"
        extras = (plantgeom_id=part.id,)
        owner = isnothing(owners) ? nothing : get(owners, part.id, nothing)
        if !isnothing(owner)
            extras = merge(extras, (source_instance_id=owner.source_instance_id,
                source_node_id=owner.source_node_id))
        end
        push!(nodes, (; name, mesh=length(meshes), extras))
        push!(meshes, _glb_mesh!(g, part.mesh, material, scale, back_material))
    end
    bin = take!(g.bin)
    doc = (;
        asset=(version="2.0", generator="PlantGeom.jl"), scene=0,
        scenes=[(nodes=collect(0:length(nodes)-1),)], nodes, meshes,
        materials=g.materials, samplers=g.samplers, textures=g.textures, images=g.images,
        accessors=g.accessors, bufferViews=g.views, buffers=[(byteLength=length(bin),)],
    )
    if !isempty(g.extensions)
        doc = merge(doc, (extensionsUsed=sort!(collect(g.extensions)),))
    end
    json = JSON.json(doc)
    padded = json * repeat(" ", mod(-sizeof(json), 4))
    total = 12 + 8 + sizeof(padded) + 8 + length(bin)
    total <= typemax(UInt32) || throw(ArgumentError("GLB exceeds 4 GiB"))
    open(path, "w") do io
        write(io, "glTF", htol(UInt32(2)), htol(UInt32(total)))
        write(io, htol(UInt32(sizeof(padded))), "JSON", padded)
        write(io, htol(UInt32(length(bin))), "BIN\0", bin)
    end
    return path
end
