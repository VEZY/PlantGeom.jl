module DirectSceneAssemblyTests
using Test
import PlantGeom as PG
import GeometryBasics as GB
import MultiScaleTreeGraph as MTG

# A third-party geometry can opt out of rendering by returning nothing.
struct OptionalMesh{M}
    mesh::M
    calls::Base.RefValue{Int}
end
function PG.geometry_to_mesh(source::OptionalMesh)
    source.calls[] += 1
    return source.mesh
end

plant() = MTG.Node(MTG.NodeMTG(:/, :Plant, 1, 1), Dict{Symbol,Any}())
function organ(root, id, symbol, geometry)
    return MTG.Node(id, root, MTG.NodeMTG(:+, symbol, id - 1, 2),
        Dict{Symbol,Any}(:geometry => geometry, :source_topology_id => id + 20))
end

@testset "Direct scene assembly" begin
    # The unreferenced fourth vertex also counts when shifting the next faces.
    points = GB.Point{3,Float64}[(0,0,0), (1,0,0), (0,1,0), (2,1,0)]
    tri = GB.Mesh(points, [GB.TriangleFace{Int}(1,2,3)])
    ref = PG.RefMesh("triangle", tri)
    mirror = PG.scale3(-1., 1., 1.)
    reflected = PG.Geometry(ref_mesh=ref, transformation=mirror)
    calls = Ref(0)
    function bend(p, lift)
        calls[] += 1
        return (-p[1], p[2], p[3] + lift * p[1]^2)
    end
    mapped = PG.PointMappedGeometry(ref, PG.OrientedPointMap(bend; orientation=-1);
        params=0.25, transformation=mirror)
    tube = PG.ExtrudedTubeGeometry([(0.,0.,0.), (2.,0.,0.)];
        radius=0.2, n_sides=8, cap_ends=true, transformation=mirror)
    root = plant()
    organ(root, 2, :Leaf, reflected)
    omitted = OptionalMesh(nothing, Ref(0))
    organ(root, 3, :Bud, omitted)
    organ(root, 4, :Leaf, mapped)
    organ(root, 5, :Stem, tube)
    custom = OptionalMesh(tri, Ref(0))
    organ(root, 6, :Flower, custom)

    # Reference path deliberately materializes and merges each part separately.
    parts = [PG.geometry_to_mesh(reflected), PG.geometry_to_mesh(mapped),
        PG.geometry_to_mesh(tube), tri]
    expected = GB.merge(parts)
    calls[] = 0
    scene = PG.prepare_scene(root)
    @test calls[] == length(points)
    @test omitted.calls[] == custom.calls[] == 1
    @test GB.coordinates(scene.merged_mesh) == GB.coordinates(expected)
    @test GB.faces(scene.merged_mesh) == GB.faces(expected)
    @test scene.face2node == [2; 4; fill(5, length(GB.faces(parts[3]))); 6]
    @test Set(keys(scene.nodes)) == Set([2,4,5,6])
    @test scene.nodes[4].source_topology_id == 24
    @test scene.nodes[2].area == 0.5
    @test scene.nodes[2].barycenter == (-1/3, 1/3, 0.)
    @test Tuple(GB.faces(scene.merged_mesh)[1]) == (1,3,2)
    @test Tuple(GB.faces(scene.merged_mesh)[2]) == (5,6,7)
    @test GB.coordinates(ref.mesh) == points

    subset, ids = PG.build_merged_mesh_with_map(root; symbol=:Leaf)
    @test ids == [2,4]
    @test GB.faces(subset) == GB.faces(expected)[1:2]
    @test GB.coordinates(subset) == GB.coordinates(expected)[1:8]
    @test PG.build_merged_mesh_with_map_threaded(root; scale=2, link=:+,
        filter_fun=n -> MTG.symbol(n) === :Flower)[2] == [6]
    @test_throws ErrorException PG.build_merged_mesh_with_map(root; symbol=:Bud)
    @test_throws ErrorException PG.build_merged_mesh_with_map(root; symbol=:Fruit)
    no_area = PG.prepare_scene(root; compute_area=false, source_topology_id=false)
    @test no_area.nodes[2].area === nothing
    @test no_area.nodes[2].source_topology_id === nothing
    @test no_area.nodes[2].barycenter == scene.nodes[2].barycenter

    @testset "Capacity after inserting a new leaf" begin
        organ(root, 7, :Leaf, reflected)
        prior_calls = (omitted.calls[], custom.calls[], calls[])
        capacity = PG._scene_capacity(MTG.children(root), scene)
        @test capacity == (length(GB.coordinates(expected)) + 4, length(GB.faces(expected)) + 1)
        @test (omitted.calls[], custom.calls[], calls[]) == prior_calls
        grown = PG.refresh_scene(scene; changed_nodes=Int[])
        @test grown.face2node == [scene.face2node; 7]
        @test length(GB.coordinates(grown.merged_mesh)) == capacity[1]
        @test custom.calls[] == prior_calls[2]
    end

    @testset "Taper before placement" begin
        axis = plant()
        stem = PG.RefMesh("axis", tri, ref.normals, nothing, ref.material, true)
        geom = PG.Geometry(ref_mesh=stem, dUp=0.25, dDwn=0.5, transformation=mirror)
        organ(axis, 2, :Internode, geom)
        assembled = PG.prepare_scene(axis).merged_mesh
        @test GB.coordinates(assembled) == GB.Point{3,Float64}[
            (0,0,0), (-1,0,0), (0,0.5,0), (-2,0.25,0)]
        @test GB.faces(assembled) == GB.faces(PG.geometry_to_mesh(geom))
        @test PG.taper(tri, 1., 1.) === tri
    end

    @testset "Leaf skeletons" begin
        for name in (:cereal, :lobed, :bipinnate, "feucafe", "feujaca")
            tree = plant()
            leaf = PG.emit_leaf!(tree; link=:/, length=0.25, width=0.1)
            proto = PG.organ_prototype(name; bend=25, twist=14)
            PG.rebuild_geometry!(tree, Dict(:Leaf => proto); root_align=false)
            local_mesh = PG.refmesh_to_mesh(leaf)
            posed = PG.prepare_scene(tree)
            @test GB.coordinates(posed.merged_mesh) == GB.coordinates(local_mesh)
            @test GB.faces(posed.merged_mesh) == GB.faces(local_mesh)
            @test all(==(MTG.node_id(leaf)), posed.face2node)
        end
    end

    @testset "Local face indices and vertex offsets" begin
        gl = GB.Mesh(GB.Point3f.(points), [GB.GLTriangleFace(1,2,3)])
        joined = PG.merge_simple_meshes([tri,gl])
        @test GB.coordinates(joined) == [points; points]
        @test Tuple.(GB.faces(joined)) == [(1,2,3),(5,6,7)]
        invalid = deepcopy(tri)
        GB.faces(invalid)[1] = GB.TriangleFace{Int}(1,2,5)
        # A local index cannot refer to a point from the following part.
        @test_throws ArgumentError PG.merge_simple_meshes([invalid, tri])
        @test isempty(GB.faces(PG._merge_meshes([])))
        @test_throws ErrorException PG.merge_simple_meshes([])
    end

    @testset "Full preparation with duplicate ids" begin
        parent = plant()
        organ(parent, 2, :Leaf, reflected)
        b = organ(parent, 3, :Leaf, PG.Geometry(ref_mesh=ref))
        setfield!(b, :id, 2)
        shared = PG.prepare_scene(parent)
        @test shared.face2node == [2,2]
        @test shared.nodes[2].area == 1.0
        @test shared.nodes[2].barycenter == (0., 1/3, 0.)
        @test isempty(shared.spans)
        @test_throws ArgumentError PG.refresh_scene(shared; changed_nodes=Int[])
    end
end
end
