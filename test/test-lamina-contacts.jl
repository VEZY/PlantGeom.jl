@testset "Local blade contact response" begin
    GB = PlantGeom.GeometryBasics
    function blade(base, elevation, len, width, drop; across=4)
        builder = PlantGeom.OrganMeshBuilder()
        PlantGeom.add_lamina!(builder, base, 0.0, elevation, len, width; steps=24, across, drop)
        PlantGeom.to_geometrybasics(builder)
    end
    a = blade((0,0,2), 0.05, 11., 4., 0.42)
    b = blade((6.3,0,-4.6), deg2rad(82), 7., 3., 0.05)
    p = copy(GB.coordinates(a))
    index = PlantGeom.MeshContactIndex([a,b])
    fit!(idx; kw...) = PlantGeom.relax_laminae!(idx; samples_per_section=9, fixed=[2], kw...)
    result = fit!(index)
    @test result.initial == [(1,2)]
    @test isempty(result.remaining) && result.remaining == PlantGeom.mesh_contacts(index)
    @test result.moved == [1]
    @test index[2] === b
    @test GB.coordinates(a) == p
    @test GB.faces(index[1]) == GB.faces(a)
    q = GB.coordinates(index[1])
    @test q[1:81] == p[1:81]
    @test maximum(last.(q .- p)) > 0.8
    lengths(v) = [norm(v[k+9]-v[k]) for k in 5:9:length(v)-9]
    @test lengths(q) ≈ lengths(p)
    area(m) = PlantGeom.lamina_metrics(m; samples_per_section=9).area
    @test isapprox(area(index[1]),area(a); rtol=1e-9)
    @test isempty(fit!(index).moved)
    @test q == GB.coordinates(index[1])

    # The predicate is checked during refinement too. Force extra clearance.
    obstacle = PlantGeom.MeshContactIndex([a,b])
    rule(i,m) = i == 1 && maximum(last.(GB.coordinates(m) .- p)) > 0.9
    @test isempty(fit!(obstacle; admissible=rule).remaining)
    @test rule(1,obstacle[1])
    blocked = PlantGeom.MeshContactIndex([a,b])
    @test fit!(blocked; admissible=(i,m) -> false).remaining == [(1,2)]
    @test fit!(blocked; max_angle=0).remaining == [(1,2)]
    @test blocked[1] === a
    @test isempty(PlantGeom.relax_laminae!(blocked; samples_per_section=9, fixed=[1,2]).moved)
    @test_throws ArgumentError fit!(blocked; max_angle=NaN)
    @test_throws ArgumentError fit!(blocked; max_angle=π)
    @test_throws ArgumentError PlantGeom.relax_laminae!(blocked; samples_per_section=8)
    @test_throws DimensionMismatch PlantGeom.relax_laminae!(blocked; samples_per_section=[9])
    @test_throws ArgumentError PlantGeom.relax_laminae!(blocked; samples_per_section=9, fixed=[0])
    @test isempty(PlantGeom.relax_laminae!(PlantGeom.MeshContactIndex(GB.Mesh[]);
                                            samples_per_section=9).moved)

    # Disconnected pairs and mixed resolutions, with both blades mobile.
    c = blade((0,20,2), 0.05, 11., 4., 0.42; across=1)
    d = blade((6.3,20,-4.6), deg2rad(82), 7., 3., 0.05)
    for _ in 1:2
        group = PlantGeom.MeshContactIndex([a,b,c,d])
        r = PlantGeom.relax_laminae!(group; samples_per_section=[9,9,3,9])
        @test r.initial == [(1,2), (3,4)]
        @test isempty(r.remaining)
        @test r.remaining == PlantGeom.mesh_contacts([group[i] for i in 1:4])
        @test r.moved == findall(i -> group[i] !== (a,b,c,d)[i], 1:4)
    end
end

@testset "Elastic contacts with free tips" begin
    GB = PlantGeom.GeometryBasics
    function make_strip(base, elevation, len, width, drop)
        builder = PlantGeom.OrganMeshBuilder()
        PlantGeom.add_lamina!(builder, base, 0.0, elevation, len, width;
                              steps=24, across=4, drop)
        PlantGeom.to_geometrybasics(builder)
    end
    top = make_strip((0,0,2), 0.05, 11., 4., 0.42)
    upright = make_strip((6.3,0,-4.6), deg2rad(82), 7., 3., 0.05)
    original = [top,upright]
    function elastic(ratio; previous=nothing)
        stiffness(i,s) = (i == 1 ? 1.0 : 0.75^4 * ratio^s) * (1 - 11s/12)^4
        idx = PlantGeom.MeshContactIndex(original)
        outcome = PlantGeom.relax_laminae!(idx; samples_per_section=9, stiffness, previous)
        @test outcome.initial == [(1,2)]
        @test outcome.moved == [1,2]
        @test isempty(outcome.remaining) && isempty(PlantGeom.mesh_contacts(idx))
        for i in 1:2
            m = original[i]
            @test GB.coordinates(m)[1:18] == GB.coordinates(idx[i])[1:18]
            @test GB.faces(m) == GB.faces(idx[i])
            a = PlantGeom.lamina_metrics(m; samples_per_section=9)
            b = PlantGeom.lamina_metrics(idx[i]; samples_per_section=9)
            @test a.midrib_length ≈ b.midrib_length
            @test isapprox(a.area,b.area;rtol=1e-9)
        end
        return idx
    end
    soft, stiff = elastic(0.1), elastic(10.0)
    movement(x,i) = maximum(norm, GB.coordinates(x[i]) .- GB.coordinates(original[i]))
    @test movement(soft,2) > 3 * movement(soft,1)
    @test movement(stiff,1) > 3 * movement(stiff,2)
    @test GB.coordinates(soft[2])[1:126] == GB.coordinates(upright)[1:126]
    previous = [GB.coordinates(soft[i]) for i in 1:2]
    base = (i,s) -> 1.0
    rest = PlantGeom._elastic_profile(upright,9,2,base,nothing)
    history = PlantGeom._elastic_profile(upright,9,2,base,previous)
    @test all(iszero,rest.changes)
    @test any(!iszero,history.changes)
    @test isapprox(PlantGeom._elastic_cost(rest,12,8,:curl,0.2),
                   4 * PlantGeom._elastic_cost(rest,12,8,:curl,0.1))
    @test PlantGeom._elastic_cost(history,12,8,:curl,0.2) !=
          PlantGeom._elastic_cost(history,12,8,:curl,-0.2)
    # A missing leaf or different tessellation has no previous material frame.
    ignored = elastic(0.1; previous=[nothing,previous[2][1:9]])
    @test all(GB.coordinates(ignored[i]) == GB.coordinates(soft[i]) for i in 1:2)
    idx = PlantGeom.MeshContactIndex(original)
    @test_throws ArgumentError PlantGeom.relax_laminae!(idx; samples_per_section=9, previous)
    @test_throws ArgumentError PlantGeom.relax_laminae!(idx; samples_per_section=9, stiffness=0)
    @test_throws ArgumentError PlantGeom.relax_laminae!(idx; samples_per_section=9,
        stiffness=(i,s) -> i == 2 ? NaN : 1.)
    @test idx[1] === top && idx[2] === upright
    veto = PlantGeom.relax_laminae!(idx; samples_per_section=9, stiffness=base,
                                     admissible=(i,m) -> false)
    @test isempty(veto.moved) && veto.initial == veto.remaining
end
