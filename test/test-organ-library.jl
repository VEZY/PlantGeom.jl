@testset "Organ catalogue and built-in drawings" begin
    builtin = mesh_catalogue(historical=false)
    @test length(builtin) == 9
    @test all(r -> r.source == :builtin && isempty(r.species), builtin)
    @test Set(r.name for r in mesh_catalogue(mode=:mechanical)) ==
        Set(["cereal", "broadleaf", "lobed"])
    @test Set(r.name for r in mesh_catalogue(historical=false, mode=:parametric)) ==
        Set(["cereal", "broadleaf", "lobed", "pinnate", "palmate"])
    @test only(mesh_catalogue(historical=false, group="coniF", organ=:needle)).name == "needle"
    @test isempty(mesh_catalogue(historical=false, species="Cherry"))
    for entry in builtin
        ref = reference_mesh(entry.name)
        @test !isempty(GeometryBasics.faces(ref.mesh))
        @test all(p -> all(isfinite, p), GeometryBasics.coordinates(ref.mesh))
        @test reference_mesh(Symbol(entry.name)).mesh !== ref.mesh
        @test organ_prototype(entry.name) isa PlantGeom.AbstractMeshPrototype
    end
    @test organ_prototype(:internode) isa PlantGeom.ExtrusionPrototype
    @test_throws ArgumentError organ_prototype(:internode; n_sides=2)
    @test_throws ArgumentError reference_mesh(:berry; twist=10)
    @test_throws ArgumentError organ_prototype(:cereal; load=1, rigidity=1, bend=5)
    for name in ("", "auto", "break", "entn106", "chap107", "../feumeri", "feumeri.smb")
        @test_throws ArgumentError reference_mesh(name)
    end
end

@testset "Historical identifiers, including offline metadata" begin
    drawings = PlantGeom._historical_drawings()
    ids = [name for r in drawings for name in (r.name, r.aliases...)]
    @test length(ids) == length(unique(ids)) == 908
    @test length(drawings) == 818
    @test all(r -> :fixed in r.modes && :mechanical ∉ r.modes && r.state == :unknown, drawings)
    @test Set(r.name for r in drawings if :parametric in r.modes) == Set(["feulit2", "feumeri"])
    @test isempty(intersect(ids, ["auto", "break", "entn106", "chap107", "internode"]))
    for (name, role) in (("feumeri", :leaf), ("fleumeri", :flower), ("frumeri", :fruit))
        r = only(filter(r -> r.name == name, drawings))
        @test r.organ == role
        @test "Wild cherry" in r.species
        @test r.confidence == :linked
    end
    pine = only(filter(r -> r.name == "aigu101", drawings))
    @test "Scots pine" in pine.species && "Conifers" in pine.group
    if isnothing(PlantGeom._organ_artifact())
        @test mesh_catalogue() == mesh_catalogue(historical=false)
        @test_throws ArgumentError reference_mesh("feumeri")
    else
        @test pine in mesh_catalogue(group="Conifers", species="scots", organ=:needle)
        @test all(id -> !isempty(GeometryBasics.faces(reference_mesh(id).mesh)), ids)
        for id in PlantGeom._TRACED_BLADES
            ref = reference_mesh(id)
            bent = reference_mesh(id; bend=30, twist=-10)
            @test GeometryBasics.coordinates(ref.mesh) ≈
                GeometryBasics.coordinates(reference_mesh(id; bend=0).mesh)
            @test last(GeometryBasics.coordinates(bent.mesh))[3] <
                last(GeometryBasics.coordinates(ref.mesh))[3]
            @test GeometryBasics.faces(ref.mesh) == GeometryBasics.faces(bent.mesh)
            @test organ_prototype(id; twist=10) isa PlantGeom.AbstractParametricPrototype
            @test_throws ArgumentError reference_mesh(id; load=0.1, rigidity=0.1)
        end
    end
end

@testset "Place an asymmetric relief with a nonstandard attachment" begin
    points = GeometryBasics.Point3f[(1, 2, 3), (2, 4, 3), (0, 4, 2)]
    ref = RefMesh("scan", GeometryBasics.Mesh(points, [GeometryBasics.TriangleFace(1,2,3)]))
    @test_throws ArgumentError organ_prototype(ref; up=(1,0,0))
    @test_throws ArgumentError organ_prototype(ref; tangent=(0,0,0))
    @test_throws ArgumentError organ_prototype(ref; reference_width=0)
    fixed = organ_prototype(ref; anchor=(1,2,3), tangent=(0,1,0))
    plant = MultiScaleTreeGraph.Node(NodeMTG(:/, :Plant, 1, 1))
    leaf = emit_leaf!(plant; link=:/, length=4.0, width=1.0)
    rebuild_geometry!(plant, Dict(:Leaf => fixed); root_align=false)
    placed = GeometryBasics.coordinates(refmesh_to_mesh(leaf))
    @test collect.(placed) ≈ [[0.,0.,0.], [4.,-0.5,0.], [4.,0.5,-2.]]
    @test GeometryBasics.coordinates(ref.mesh) == points
end

@testset "SMB polygon reader" begin
    # A quad authored here, with no external fixtures.
    function quad(; last_id=3)
        io = IOBuffer()
        put(i) = write(io, hton(Int32(i)))
        put(1); put(4); put(4); put(0)
        for id in (0, 1, 2, last_id)
            put(0); put(id); write(io, UInt16(0))
        end
        for (x,y) in ((0,0),(1,0),(1,1),(0,1)), v in (0,0,1,x,y,0,0,0,0)
            write(io, hton(reinterpret(UInt32, Float32(v))))
        end
        take!(io)
    end
    read_mesh = PlantGeom._read_smb_mesh
    data = quad()
    @test length(GeometryBasics.faces(read_mesh(data))) == 2
    @test length(GeometryBasics.coordinates(read_mesh([data; 0xff]))) == 4
    @test_throws ArgumentError read_mesh(UInt8[])
    @test_throws ArgumentError read_mesh(data[1:end-1])
    @test_throws ArgumentError read_mesh(quad(last_id=4))
    @test_throws ArgumentError read_mesh([data; 0x00])
end
