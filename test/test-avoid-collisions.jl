@testset "Avoiding collisions on existing meshes" begin
    GB = PlantGeom.GeometryBasics
    point(x, y, z) = GB.Point{3,Float64}(x, y, z)
    triangle(a, b, c) = GB.Mesh([a, b, c], [GB.TriangleFace{Int}(1, 2, 3)])
    # At y = 3 the horizontal patch crosses the vertical one at x = 8.
    # A hinge ten units away can lift the patch clear in either direction.
    a = triangle(point(7, 2, 1), point(9, 3, 1), point(7, 4, 1))
    b = triangle(point(8, 2.5, 0.8), point(8, 3.5, 0.8), point(8, 3, 1.2))
    origin = point(-2, 3, 1)
    hinge = PlantGeom.OrganPivot(origin; axis=(0, 5, 0), limit_deg=8)
    free = PlantGeom.OrganPivot(origin; limit_deg=8)
    original = copy(GB.coordinates(a))
    fixed = copy(GB.coordinates(b))
    fresh(index) = PlantGeom.mesh_contacts([index[i] for i in 1:length(index)])

    @testset "Rigid poses and companion geometry" begin
        for pivot in (hinge, free)
            index = PlantGeom.MeshContactIndex([a, b])
            result = PlantGeom.avoid_collisions!(index, [pivot, nothing])
            @test result.initial == [(1, 2)]
            @test result.remaining == PlantGeom.mesh_contacts(index) == fresh(index)
            @test isempty(result.remaining)
            @test result.rotated == result.moved == [1]
            @test isempty(result.bent)
            @test length(result.angles_deg) == length(result.transforms) == 2
            @test 0 < hypot(result.angles_deg[1]...) <= 8 + 1e-10
            @test result.angles_deg[2] == (0, 0)
            @test index[2] === b
            @test GB.coordinates(a) == original && GB.coordinates(b) == fixed
            @test GB.faces(index[1]) == GB.faces(a)
            pose = result.transforms[1]
            @test pose(origin) ≈ origin
            @test all(pose(p) ≈ q for (p, q) in zip(original, GB.coordinates(index[1])))
            @test all(result.transforms[2](p) ≈ p for p in fixed)
            # A companion point off the blade plane must move rigidly with it.
            tip = point(7.5, 3, 2)
            for p in original
                @test sum(abs2, pose(tip) - pose(p)) ≈ sum(abs2, tip - p)
            end
            if pivot === hinge
                @test pose(point(-2, 7, 1)) ≈ point(-2, 7, 1)
                @test getindex.(GB.coordinates(index[1]), 2) ≈ getindex.(original, 2)
            end
            # A second call on the resolved geometry applies no further rotation.
            settled = copy(GB.coordinates(index[1]))
            again = PlantGeom.avoid_collisions!(index, [pivot, nothing])
            @test isempty(again.initial) && isempty(again.moved)
            @test GB.coordinates(index[1]) == settled
            @test all(again.transforms[1](p) ≈ p for p in settled)
        end
    end

    @testset "A pair that must turn together" begin
        # The half-height of the obstacle lies between the two displacements.
        # Neither mesh can clear the other on its own. A cached hit against
        # the partner must not veto a joint trial in the second search.
        @test 10 * tand(0.8) < 0.2 < 10 * tand(1.6)
        small = PlantGeom.OrganPivot(origin; axis=(0, 1, 0), limit_deg=0.8)
        index = PlantGeom.MeshContactIndex([a, b])
        single = PlantGeom.avoid_collisions!(index, [small, small]; passes=1)
        @test single.remaining == [(1, 2)] && isempty(single.moved)
        pair = PlantGeom.avoid_collisions!(index, [small, small]; passes=2)
        @test pair.initial == [(1, 2)] && isempty(pair.remaining)
        @test isempty(fresh(index))
        @test pair.rotated == pair.moved == [1, 2]
        @test pair.angles_deg[1][1] * pair.angles_deg[2][1] < 0
        @test all(angle -> iszero(angle[2]) && abs(angle[1]) <= 0.8, pair.angles_deg)
    end

    @testset "Obstacles, limits and vetoes" begin
        # The guards miss both input triangles. Each blocks one direction
        # at every angle large enough to remove the original crossing.
        guard(s) = triangle(point(7.8, 2, 1 + 0.02s), point(7.8, 4, 1 + 0.02s),
                            point(7.8, 3, 1 + 2s))
        for sign in (-1, 1)
            wall = guard(sign)
            index = PlantGeom.MeshContactIndex([a, b, wall])
            r = PlantGeom.avoid_collisions!(index, [hinge, nothing, nothing])
            @test r.initial == [(1, 2)]
            @test isempty(r.remaining) && isempty(fresh(index))
            @test r.rotated == [1]
            @test all(p -> sign * (p[3] - 1) < 0, GB.coordinates(index[1]))
            @test index[2] === b && index[3] === wall
        end
        trapped = PlantGeom.MeshContactIndex([a, b, guard(1), guard(-1)])
        r = PlantGeom.avoid_collisions!(trapped, [hinge, nothing, nothing, nothing])
        @test r.initial == r.remaining == fresh(trapped) == [(1, 2)]
        @test isempty(r.moved) && trapped[1] === a
        tiny = PlantGeom.OrganPivot(origin; axis=(0, 1, 0), limit_deg=0.1)
        for pivot in (nothing, tiny, hinge)
            index = PlantGeom.MeshContactIndex([a, b])
            r = PlantGeom.avoid_collisions!(index, [pivot, nothing];
                admissible=(i, mesh) -> pivot !== hinge)
            @test r.initial == r.remaining == [(1, 2)]
            @test isempty(r.moved) && isempty(r.rotated) && isempty(r.bent)
            @test index[1] === a && index[2] === b
        end
    end

    @testset "Rigid meshes and flexible strips in one index" begin
        # Reuse the crossed strips from the lamina contact tests, translated
        # away from the triangles. Only the upper blade is allowed to bend.
        function strip(base, elevation, len, width, drop)
            builder = PlantGeom.OrganMeshBuilder()
            PlantGeom.add_lamina!(builder, base, 0.0, elevation, len, width;
                                  steps=24, across=4, drop)
            PlantGeom.to_geometrybasics(builder)
        end
        top = strip((0, 20, 2), 0.05, 11., 4., 0.42)
        upright = strip((6.3, 20, -4.6), deg2rad(82), 7., 3., 0.05)
        anchored = PlantGeom.OrganPivot((0, 20, 2); limit_deg=0)
        index = PlantGeom.MeshContactIndex([top, upright, a, b])
        r = PlantGeom.avoid_collisions!(index, [anchored, nothing, hinge, nothing];
                                        samples_per_section=[9, 0, 0, 0])
        @test r.initial == [(1, 2), (3, 4)]
        @test isempty(r.remaining) && r.remaining == fresh(index)
        @test r.rotated == [3] && r.bent == [1] && r.moved == [1, 3]
        @test index[2] === upright && index[4] === b
        @test r.angles_deg[1] == (0, 0)
        @test all(r.transforms[1](p) ≈ p for p in GB.coordinates(top))
        @test GB.coordinates(index[1])[1:18] == GB.coordinates(top)[1:18]
        @test GB.faces(index[1]) == GB.faces(top)
        metrics(m) = PlantGeom.lamina_metrics(m; samples_per_section=9)
        @test isapprox(metrics(index[1]).area, metrics(top).area; rtol=1e-9)
        @test metrics(index[1]).midrib_length ≈ metrics(top).midrib_length
        veto = PlantGeom.MeshContactIndex([top, upright])
        assessed = Set{Int}()
        stiffness(i, s) = (push!(assessed, i); 1.0)
        blocked = PlantGeom.avoid_collisions!(veto, [anchored, nothing];
            samples_per_section=9, stiffness, admissible=(i, m) -> false)
        @test assessed == Set([1])
        @test blocked.remaining == [(1, 2)] && isempty(blocked.moved)
        @test veto[1] === top && veto[2] === upright
    end

    @testset "Invalid pivot and mesh specifications" begin
        for limit in (-1, 91, Inf, NaN, true)
            @test_throws ArgumentError PlantGeom.OrganPivot(origin; limit_deg=limit)
        end
        @test_throws ArgumentError PlantGeom.OrganPivot((0, 1))
        @test_throws ArgumentError PlantGeom.OrganPivot((0, NaN, 1))
        @test_throws ArgumentError PlantGeom.OrganPivot(origin; axis=(0, 0, 0))
        @test_throws ArgumentError PlantGeom.OrganPivot(origin; axis=(0, Inf, 1))
        index = PlantGeom.MeshContactIndex([a, b])
        pivots = [hinge, nothing]
        @test_throws DimensionMismatch PlantGeom.avoid_collisions!(index, [hinge])
        @test_throws ArgumentError PlantGeom.avoid_collisions!(index, pivots; passes=-1)
        @test_throws DimensionMismatch PlantGeom.avoid_collisions!(index, pivots;
                                                                  samples_per_section=[0])
        @test_throws ArgumentError PlantGeom.avoid_collisions!(index, pivots;
                                                              samples_per_section=[4, 0])
        @test index[1] === a && index[2] === b
    end
end

@testset "Priority obstacles, bounded steps and procedural poses" begin
    GB = PlantGeom.GeometryBasics
    p = GB.Point{3,Float64}
    patch(z) = GB.Mesh([p(9,-1,z),p(11,-1,z),p(10,1,z)], [GB.TriangleFace{Int}(1,2,3)])
    m = patch(0)
    hinge = PlantGeom.OrganPivot((0,0,0); axis=(0,1,0), limit_deg=8)
    protected = [PlantGeom.ContactSphere((10,0,0), 0.3)]
    index = PlantGeom.MeshContactIndex([m])
    fit = PlantGeom.avoid_collisions!(index, [hinge]; protected)
    @test fit.rotated == [1] && isempty(fit.obstructed)
    @test !PlantGeom.has_mesh_contact(index[1], protected)
    @test isempty(fit.initial) && isempty(fit.remaining)
    @test !iszero(fit.angles_deg[1][1]) && iszero(fit.angles_deg[1][2])
    for pivot in [nothing, PlantGeom.OrganPivot((0,0,0); limit_deg=0)]
        immobile = PlantGeom.MeshContactIndex([m])
        result = PlantGeom.avoid_collisions!(immobile, [pivot]; protected)
        @test result.obstructed == [1] && isempty(result.moved)
        @test immobile[1] === m
    end
    for previous in ((5., 0.), (0.,0.)), step in (0., 1., 3., Inf)
        trials = PlantGeom.pivot_angles(hinge; previous, step_deg=step)
        @test previous in trials
        @test all(a -> abs(a[1]-previous[1]) <= step+1e-10 &&
                       abs(a[1]) <= 8 && iszero(a[2]), trials)
    end
    @test_throws ArgumentError PlantGeom.pivot_angles(hinge; previous=(9,0))
    @test_throws ArgumentError PlantGeom.pivot_angles(hinge; previous=(1,1))
    @test_throws ArgumentError PlantGeom.pivot_angles(hinge; step_deg=-1)
    @test_throws ArgumentError PlantGeom.avoid_collisions!(index, [hinge]; stiffness=(i,s)->1.)
    @test_throws ArgumentError PlantGeom.avoid_collisions!(index, [hinge]; initial_angles=[(1,0)])
    @test_throws ArgumentError PlantGeom.avoid_collisions!(index, [42])
    @test isempty(PlantGeom.avoid_collisions!(PlantGeom.MeshContactIndex([]), []).moved)

    # A model may rebuild the same temporary mesh at each evaluation.
    scratch = patch(0)
    function trial(i,a)
        copyto!(GB.coordinates(scratch), GB.coordinates(patch(a[1])))
        scratch
    end
    model = PlantGeom.MeshContactIndex([m])
    firstfit = PlantGeom.avoid_collisions!(model, [hinge]; pose=trial, protected)
    @test firstfit.rotated == [1] && isnothing(firstfit.transforms)
    @test isempty(firstfit.obstructed)
    saved = copy(GB.coordinates(model[1]))
    trial(1,(0.,0.))
    @test GB.coordinates(model[1]) == saved
    @test GB.coordinates(model[1]) !== GB.coordinates(scratch)
    @test GB.faces(model[1]) !== GB.faces(scratch)
    restored = PlantGeom.MeshContactIndex([m])
    repeated = PlantGeom.avoid_collisions!(restored, [hinge]; protected, pose=trial,
        step_deg=0, previous_angles=firstfit.angles_deg)
    @test repeated.angles_deg == firstfit.angles_deg
    @test GB.coordinates(restored[1]) == saved

    # The incoming 1° pose is clear but missing from the 2° sampling grid.
    # No other permitted angle clears the sphere in a 1° step.
    offgrid = PlantGeom.MeshContactIndex([patch(1)])
    fit = PlantGeom.avoid_collisions!(offgrid, [hinge]; protected, pose=trial,
        initial_angles=[(1.,0.)], previous_angles=[(0.,0.)], step_deg=1)
    @test fit.angles_deg == [(1.,0.)]
    @test isempty(fit.obstructed) && isempty(fit.moved)

    # A failure during a second, independent contact cannot publish the first.
    scene = PlantGeom.MeshContactIndex([m, patch(5)])
    both = [protected[1], PlantGeom.ContactSphere((10,0,5),0.3)]
    @test_throws ErrorException PlantGeom.avoid_collisions!(scene, [hinge,hinge];
        protected=both, admissible=(i, t) -> i == 1 || error("rejected callback"))
    @test scene[1] === m
end
@testset "Only unmoved obstacles can reject a repeated pose" begin
    pose = (2.0, 0.0)
    seen = Dict(pose => [(2,0), (3,1)], (0.0,2.0) => Tuple{Int,Int}[])
    cache = (rejected=[seen], versions=[1,0,1])
    @test PlantGeom._still_blocked(cache,1,pose,2)
    @test PlantGeom._still_blocked(cache,1,pose,3,[2])
    @test !PlantGeom._still_blocked(cache,1,pose,3,[2,3])
    cache.versions[3] += 1
    @test !PlantGeom._still_blocked(cache,1,pose,2)
    @test !PlantGeom._still_blocked(cache,1,pose,1; ignore=2)
    @test PlantGeom._still_blocked(cache,1,pose,1)
    cache.versions[2] += 1
    @test !PlantGeom._still_blocked(cache,1,pose,1)
    @test PlantGeom._still_blocked(cache,1,(0.,2.),2)
    @test !PlantGeom._still_blocked(cache,1,(0.,0.),1)
end

@testset "A tangent guard still requires clearance" begin
    GB = PlantGeom.GeometryBasics
    mesh = GB.Mesh([GB.Point3f(9,-1,0), GB.Point3f(11,-1,0), GB.Point3f(10,1,0)],
                   [GB.GLTriangleFace(1,2,3)])
    index = PlantGeom.MeshContactIndex([mesh])
    protected = [PlantGeom.ContactSphere((10,0,1), 1.)]
    @test PlantGeom.has_mesh_contact(mesh, protected)
    fit = PlantGeom.avoid_collisions!(index, [PlantGeom.OrganPivot((0,0,0); axis=(0,1,0))];
                                     protected)
    @test fit.rotated == [1] && isempty(fit.obstructed)
    @test !PlantGeom.has_mesh_contact(index[1], protected)
end
