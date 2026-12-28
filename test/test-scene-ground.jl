@testset "Ground cells keep a private role across scene refreshes" begin
    scene = make_scene(domain=(-1.0, -1.0, 1.0, 1.0)) do builder
        add_ground!(builder; nx=2, ny=1)
    end
    @test !PlantGeom._is_ground_node(scene.mtg)
    @test all(PlantGeom._is_ground_node, children(scene.mtg))

    add_ground!(scene; nx=1, ny=1, z=0.25, group="terrace", type="Tile",
        id=42, albedo=0.2, _scene_ground=false)
    cells = children(scene.mtg)
    @test length(cells) == 3
    @test all(PlantGeom._is_ground_node, cells)
    @test last(cells)[:albedo] == 0.2
    @test last(cells)[:group] == "terrace"
    @test last(cells)[:type] == "Tile"

    # Metadata from an ordinary object can match the defaults of add_ground!.
    other = MultiScaleTreeGraph.Node(NodeMTG(:/, :Cobblestone, 1, 0),
        Dict{Symbol,Any}(:group => "pavement", :type => "Cobblestone", :id => -1))
    @test !PlantGeom._is_ground_node(other)

    mktempdir() do dir
        write_ops(joinpath(dir, "ground.ops"), scene.mtg)
        objects = readdir(joinpath(dir, "objects"); join=true)
        @test length(objects) == length(cells)
        @test all(path -> !occursin("_scene_ground", read(path, String)), objects)
    end
end
