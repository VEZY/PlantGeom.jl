module BotanicalGLBTests

using Test, PlantGeom
using Colors: RGB
import GeometryBasics as GB
import PlantGeom: JSON, Zlib_jll

word(io) = ltoh(read(io, UInt32))
function parse_glb(path)
    open(path) do io
        @test String(read(io, 4)) == "glTF"
        @test word(io) == 2
        @test word(io) == filesize(path)
        json_length = word(io)
        @test json_length % 4 == 0
        @test String(read(io, 4)) == "JSON"
        doc = JSON.parse(String(read(io, json_length)))
        bin_length = word(io)
        @test bin_length == only(doc["buffers"])["byteLength"]
        @test String(read(io, 4)) == "BIN\0"
        bin = read(io, bin_length)
        @test eof(io)
        @test length(bin) == bin_length
        @test all(doc["bufferViews"]) do v
            v["byteOffset"] % 4 == 0 && v["byteOffset"] + v["byteLength"] <= length(bin)
        end
        return doc, bin
    end
end

function bytes(doc, bin, view)
    v = doc["bufferViews"][view+1]
    return bin[v["byteOffset"]+1:v["byteOffset"]+v["byteLength"]]
end

# Read the exported RGB rows independently of the PNG writer. Check every
# pixel so that a transpose or flip also fails on square texture maps.
function check_png(png, expected)
    io = IOBuffer(png)
    @test read(io, 8) == UInt8[137, 80, 78, 71, 13, 10, 26, 10]
    @test ntoh(read(io, UInt32)) == 13
    @test String(read(io, 4)) == "IHDR"
    h, w = size(expected)
    @test ntoh(read(io, UInt32)) == w
    @test ntoh(read(io, UInt32)) == h
    @test read(io, 5) == UInt8[8, 2, 0, 0, 0]
    skip(io, 4)
    length_data = ntoh(read(io, UInt32))
    @test String(read(io, 4)) == "IDAT"
    data = read(io, length_data)
    raw = Matrix{UInt8}(undef, 1 + 3w, h)
    len = Ref(Culong(length(raw)))
    status = ccall((:uncompress, Zlib_jll.libz), Cint,
        (Ptr{UInt8}, Ref{Culong}, Ptr{UInt8}, Culong), raw, len, data, length(data))
    @test status == 0
    @test len[] == length(raw)
    @test all(==(1), raw[1, :])
    for i in 5:1+3w
        raw[i, :] .+= raw[i-3, :]
    end
    @test vec(raw[2:end, :]) == reinterpret(UInt8, vec(permutedims(expected)))
end

@testset "Botanical GLB" begin
    points = GB.Point3f[(0, 0, 1), (2, 0, 1), (0, 3, 1)]
    mesh = GB.Mesh(points, [GB.TriangleFace{Int}(1, 2, 3)])
    uv = GB.Vec2f[(0, 0), (1, 0), (0, 1)]
    parts = [
        BotanicalMesh(31, mesh, leaf_material(); uv),
        BotanicalMesh(92, mesh, leaf_material(); uv),
        BotanicalMesh(57, mesh, cherry_material(); uv),
        BotanicalMesh(84, mesh, bark_material(); uv),
        BotanicalMesh(19, mesh, leaf_material(; age=0); uv),
    ]
    mktempdir() do dir
        path = joinpath(dir, "plant.glb")
        @test_throws ArgumentError write_glb(path, empty(parts))
        @test_throws ArgumentError write_glb(path, parts; meters_per_unit=0)
        @test_throws ArgumentError write_glb(path, parts; meters_per_unit=Inf)
        @test !isfile(path)
        owners = Dict(31 => SourceOwnerKey(8, 77), 92 => SourceOwnerKey(9, 77))
        @test write_glb(path, parts; resolution=64, meters_per_unit=0.01, owners) == path
        doc, bin = parse_glb(path)
        @test doc["nodes"][1]["extras"]["source_instance_id"] == 8
        @test doc["nodes"][2]["extras"]["source_instance_id"] == 9
        @test doc["nodes"][2]["extras"]["source_node_id"] == 77
        @test !haskey(doc["nodes"][3]["extras"], "source_node_id")
        @test doc["asset"]["version"] == "2.0"
        @test [n["extras"]["plantgeom_id"] for n in doc["nodes"]] == [31, 92, 57, 84, 19]
        @test [n["mesh"] for n in doc["nodes"]] == 0:4
        prims = [only(m["primitives"]) for m in doc["meshes"]]
        @test [p["material"] for p in prims] == [0, 0, 1, 2, 3]
        attrs = first(prims)["attributes"]
        accessor(i) = doc["accessors"][i+1]
        data(i) = bytes(doc, bin, accessor(i)["bufferView"])
        floats(i) = reinterpret(Float32, ltoh.(reinterpret(UInt32, data(attrs[i]))))
        @test floats("POSITION") == Float32[0, .01, 0, .02, .01, 0, 0, .01, -.03]
        @test floats("NORMAL") == repeat(Float32[0, 1, 0], 3)
        @test floats("TANGENT") == repeat(Float32[1, 0, 0, -1], 3)
        @test floats("TEXCOORD_0") == Float32[0, 0, 1, 0, 0, 1]
        @test Float32.(accessor(attrs["POSITION"])["min"]) == Float32[0, .01, -.03]
        @test Float32.(accessor(attrs["POSITION"])["max"]) == Float32[.02, .01, 0]
        @test ltoh.(reinterpret(UInt16, data(first(prims)["indices"]))) == UInt16[0, 1, 2]

        @test length(doc["materials"]) == 4
        leaf, cherry, bark, young = doc["materials"]
        @test young["normalTexture"] == leaf["normalTexture"]
        mature_pbr = leaf["pbrMetallicRoughness"]
        young_pbr = young["pbrMetallicRoughness"]
        @test mature_pbr["metallicRoughnessTexture"] == young_pbr["metallicRoughnessTexture"]
        @test mature_pbr["baseColorTexture"] != young_pbr["baseColorTexture"]
        @test leaf["doubleSided"]
        @test Set(doc["extensionsUsed"]) ==
            Set(["KHR_materials_clearcoat", "KHR_materials_diffuse_transmission"])
        transmission = leaf["extensions"]["KHR_materials_diffuse_transmission"]
        @test transmission["diffuseTransmissionFactor"] ≈ parts[1].material.translucency
        coat = cherry["extensions"]["KHR_materials_clearcoat"]
        @test coat["clearcoatFactor"] ≈ parts[3].material.coat
        for (mat, part) in zip(doc["materials"], parts[[1, 3, 4, 5]])
            maps = botanical_textures(part.material; resolution=64)
            pbr = mat["pbrMetallicRoughness"]
            @test pbr["metallicFactor"] == 0
            for (info, pixels) in ((pbr["baseColorTexture"], maps.albedo),
                (mat["normalTexture"], maps.normal),
                (pbr["metallicRoughnessTexture"], maps.roughness))
                texture = doc["textures"][info["index"]+1]
                image = doc["images"][texture["source"]+1]
                @test image["mimeType"] == "image/png"
                check_png(bytes(doc, bin, image["bufferView"]), pixels)
            end
        end
        @test length(doc["images"]) == 10
        @test parts[1].mesh.position == points
        @test parts[1].mesh.uv == uv

        fruits = [BotanicalMesh(i, mesh, fruit_material(p); uv)
                  for (i, p) in enumerate((:blueberry, :orange))]
        write_glb(path, fruits; resolution=32)
        fruit_doc, fruit_bin = parse_glb(path)
        @test [n["name"] for n in fruit_doc["nodes"]] == ["blueberry-1", "orange-2"]
        blue, orange = fruit_doc["materials"]
        @test !haskey(blue, "extensions")
        @test orange["extensions"]["KHR_materials_clearcoat"]["clearcoatFactor"] ≈ 0.08
        for (mat, part) in zip(fruit_doc["materials"], fruits)
            info = mat["pbrMetallicRoughness"]["baseColorTexture"]
            tex = fruit_doc["textures"][info["index"]+1]
            image = fruit_doc["images"][tex["source"]+1]
            maps = botanical_textures(part.material; resolution=32)
            check_png(bytes(fruit_doc, fruit_bin, image["bufferView"]), maps.albedo)
        end
    end
end

@testset "Leaf scans on opposite faces of one GLB node" begin
    points = GB.Point3f[(0, 0, 0), (1, 0, 0), (1, 1, 0.3), (0, 1, 0)]
    faces = [GB.TriangleFace{Int}(1, 2, 3), GB.TriangleFace{Int}(1, 3, 4)]
    mesh = GB.Mesh(points, faces)
    uv = GB.Vec2f[(0, 0), (1, 0), (1, 1), (0, 1)]
    scan = BotanicalScan(; albedo=[RGB(1, 0, 0) RGB(0, 1, 0)],
        normal=fill(RGB(0.5, 0.8, 0.9), 1, 1), roughness=fill(0.2, 1, 1))
    back_scan = BotanicalScan(; albedo=[RGB(0, 0, 1) RGB(1, 0, 1)],
        normal=fill(RGB(0.8, 0.5, 0.9), 1, 1), roughness=fill(0.6, 1, 1))
    leaf = leaf_material(; scan, back_scan)
    parts = [BotanicalMesh(i, mesh, leaf; uv) for i in (38, 42)]
    push!(parts, BotanicalMesh(57, mesh, leaf_material(; scan); uv))
    mktempdir() do dir
        path = write_glb(joinpath(dir, "faces.glb"), parts; resolution=16,
            owners=Dict(38 => SourceOwnerKey(8, 77)))
        doc, bin = parse_glb(path)
        @test [n["extras"]["plantgeom_id"] for n in doc["nodes"]] == [38, 42, 57]
        @test doc["nodes"][1]["extras"]["source_node_id"] == 77
        @test length(doc["meshes"]) == 3
        @test length(doc["materials"]) == 3
        @test length(doc["images"]) == length(doc["textures"]) == 6
        @test [m["doubleSided"] for m in doc["materials"]] == [false, false, true]
        @test [m["name"] for m in doc["materials"]] == ["leaf-front-1", "leaf-back-2", "leaf-3"]
        @test [[p["material"] for p in m["primitives"]] for m in doc["meshes"]] ==
            [[0, 1], [0, 1], [2]]

        front, back = doc["meshes"][1]["primitives"]
        a, b = front["attributes"], back["attributes"]
        @test a["POSITION"] == b["POSITION"]
        @test a["TEXCOORD_0"] == b["TEXCOORD_0"]
        data(i) = bytes(doc, bin, doc["accessors"][i+1]["bufferView"])
        floats(i) = reinterpret(Float32, ltoh.(reinterpret(UInt32, data(i))))
        indices(p) = ltoh.(reinterpret(UInt16, data(p["indices"])))
        @test indices(front) == UInt16[0, 1, 2, 0, 2, 3]
        @test indices(back) == UInt16[0, 2, 1, 0, 3, 2]
        @test floats(a["NORMAL"]) == -floats(b["NORMAL"])
        ta = reshape(floats(a["TANGENT"]), 4, :)
        tb = reshape(floats(b["TANGENT"]), 4, :)
        @test ta[1:3, :] == tb[1:3, :]
        @test ta[4, :] == -tb[4, :]
        for (side, p) in ((:front, front), (:back, back))
            mat = doc["materials"][p["material"]+1]
            maps = botanical_textures(leaf; resolution=16, side)
            pbr = mat["pbrMetallicRoughness"]
            for (info, pixels) in ((pbr["baseColorTexture"], maps.albedo),
                (mat["normalTexture"], maps.normal),
                (pbr["metallicRoughnessTexture"], maps.roughness))
                texture = doc["textures"][info["index"]+1]
                image = doc["images"][texture["source"]+1]
                check_png(bytes(doc, bin, image["bufferView"]), pixels)
            end
        end
        @test parts[1].mesh.faces == faces
        @test parts[1].mesh.position == points
        @test parts[1].mesh.uv == uv
    end
end

end
