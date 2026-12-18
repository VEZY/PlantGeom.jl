# Face records and point order follow Symbole::read (OutputObj). Only the
# reference surface is needed. Skip normals, display attributes and UV data.
_smb_int(io) = Int(ntoh(read(io, Int32)))
_smb_float(io) = reinterpret(Float32, ntoh(read(io, UInt32)))

function _read_smb_mesh(data::Vector{UInt8})
    io = IOBuffer(data)
    bytesavailable(io) >= 8 || throw(ArgumentError("Missing SMB header"))
    nf, nv = abs(_smb_int(io)), abs(_smb_int(io))
    # Bound counts by the input itself before allocating. A face header uses
    # eight bytes, a corner ten, and each point contains nine Float32 values.
    0 < nf && 0 < nv && 8nf + 36nv <= bytesavailable(io) ||
        throw(ArgumentError("Invalid SMB record counts"))
    faces = GeometryBasics.TriangleFace{Int}[]
    start = length(data) - 36nv
    for _ in 1:nf
        position(io) + 8 <= start || throw(ArgumentError("Truncated SMB face"))
        n = _smb_int(io)
        skip(io, 4)
        0 < n && position(io) + 10n <= start || throw(ArgumentError("Invalid SMB face size"))
        first_id = last_id = 0
        for j in 1:n
            skip(io, 4)
            id = abs(_smb_int(io)) + 1
            id <= nv || throw(ArgumentError("Invalid SMB vertex index"))
            skip(io, 2)
            if j == 1
                first_id = id
            elseif j >= 3 && first_id != last_id && first_id != id && last_id != id
                # Use the same polygon fan as PlantGeom's OPF reader.
                push!(faces, (first_id, last_id, id))
            end
            last_id = id
        end
    end
    # entn101 has a single end marker after the point block.
    position(io) == start || (position(io) + 1 == start && last(data) == 0xff) ||
        throw(ArgumentError("Unexpected SMB record size"))
    points = Vector{GeometryBasics.Point3f}(undef, nv)
    for i in eachindex(points)
        skip(io, 12)
        p = GeometryBasics.Point3f(_smb_float(io), _smb_float(io), _smb_float(io))
        all(isfinite, p) || throw(ArgumentError("Nonfinite SMB vertex"))
        points[i] = p
        skip(io, 12)
    end
    filter!(faces) do f
        a, b, c = (points[i] for i in f)
        !iszero(cross(b-a, c-a))
    end
    isempty(faces) && throw(ArgumentError("No surface triangles in this SMB file"))
    return GeometryBasics.Mesh(points, faces)
end
