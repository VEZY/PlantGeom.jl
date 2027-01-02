@testset "Motion budgets and contact priorities" begin
    PG = PlantGeom
    GB = PG.GeometryBasics
    point(p) = GB.Point{3,Float64}(p)
    triangle(a, b, c) = GB.Mesh(point.([a, b, c]), [GB.TriangleFace{Int}(1, 2, 3)])
    patch = triangle((7, 2, 1), (9, 3, 1), (7, 4, 1))
    wall = triangle((8, 2.5, 0.8), (8, 3.5, 0.8), (8, 3, 1.2))
    hinge = PG.OrganPivot((-2, 3, 1); axis=(0, 1, 0), limit_deg=8)
    fresh() = PG.MeshContactIndex([patch, wall])
    pivots = [hinge, nothing]
    @testset "Rigid and joint rotations" begin
        for settings in ((;max_displacement=0.01), (;max_displacement=[0., Inf]),
                         (;movement_weight=1000.))
            idx = fresh()
            r = PG.avoid_collisions!(idx, pivots; settings...)
            @test r.initial == r.remaining == [(1, 2)]
            @test isempty(r.moved) && idx[1] === patch && idx[2] === wall
        end
        idx = fresh()
        r = PG.avoid_collisions!(idx, pivots; max_displacement=[0.2, 0.0], movement_weight=1)
        @test r.moved == [1] && isempty(r.remaining)
        @test maximum(norm, GB.coordinates(idx[1]) .- GB.coordinates(patch)) <= 0.2sqrt(8)
        pair = fill(PG.OrganPivot((-2, 3, 1); axis=(0, 1, 0), limit_deg=0.8), 2)
        @test PG.avoid_collisions!(fresh(), pair; movement_weight=1).moved == [1, 2]
        @test isempty(PG.avoid_collisions!(fresh(), pair; movement_weight=100).moved)
        @test isempty(PG.avoid_collisions!(fresh(), pair; max_displacement=[1., 0.01]).moved)
        # Protection overrides the soft penalty but respects a hard cap.
        ball = PG.ContactSphere((8, 3, 1), 0.2)
        guard(; kw...) = PG.avoid_collisions!(PG.MeshContactIndex([patch]), [hinge];
                                             protected=[ball], kw...)
        @test guard(max_displacement=0.01).obstructed == [1]
        @test isempty(guard(movement_weight=1e6).obstructed)
    end

    function strip(base, angle, len, width, drop)
        b = PG.OrganMeshBuilder()
        PG.add_lamina!(b, base, 0., angle, len, width; steps=24, across=4, drop)
        PG.to_geometrybasics(b)
    end
    top = strip((0, 0, 2), 0.05, 11., 4., 0.42)
    upright = strip((6.3, 0, -4.6), deg2rad(82), 7., 3., 0.05)
    blades = [top, upright]
    length_of(m) = PG.lamina_metrics(m; samples_per_section=9).midrib_length
    function change(a, b)
        p, q = GB.coordinates(a), GB.coordinates(b)
        peak = maximum(norm, q .- p) / length_of(a)
        strain = maximum(abs(norm(q[x]-q[y])/norm(p[x]-p[y]) - 1)
            for (i,j,k) in GB.faces(a) for (x,y) in ((i,j),(i,k),(k,j)) if p[x] != p[y])
        return peak, strain
    end
    @testset "Each blade keeps its own limits" begin
        for kw in ((;max_angle=[pi/3, 0.]), (;max_displacement=[1., 0.]),
                   (;max_strain=[0.25, 0.]))
            idx = PG.MeshContactIndex(blades)
            r = PG.relax_laminae!(idx; samples_per_section=9, kw...)
            @test r.moved == [1] && isempty(r.remaining)
            @test idx[2] === upright
        end
        for kw in ((;max_angle=0.), (;max_strain=0.), (;max_displacement=0.01),
                   (;movement_weight=1e6))
            idx = PG.MeshContactIndex(blades)
            r = PG.relax_laminae!(idx; samples_per_section=9, kw...)
            @test r.remaining == [(1,2)] && isempty(r.moved)
            @test idx[1] === top && idx[2] === upright
        end
        cap = [0.2, 0.25]
        strain = [0.15, 0.1]
        for weight in (0, 10, 2000)
            idx = PG.MeshContactIndex(blades)
            r = PG.avoid_collisions!(idx, [PG.OrganPivot((0, 0, 2)), PG.OrganPivot((6.3, 0, -4.6))];
                samples_per_section=9, max_angle=deg2rad.([35, 40]), max_strain=strain,
                max_displacement=cap, movement_weight=weight)
            @test r.remaining == PG.mesh_contacts(idx)
            penalty = 0.
            for i in 1:2
                d, e = change(blades[i], idx[i])
                @test d <= cap[i] + 1e-10
                @test e <= strain[i] + 1e-10
                penalty += weight*d^2
            end
            @test length(r.remaining) + penalty <= length(r.initial)
        end
        # The second stage must measure from the input even after a pivot.
        idx = PG.MeshContactIndex(blades)
        limits = PG._motion_limits(idx, [9,9], Int[], pi/3, 0.25, 0.1, 100)
        offset(x) = GB.Mesh([p + GB.Vec3d(x*length_of(top),0.,0.) for p in GB.coordinates(top)],
                            GB.faces(top))
        idx[1] = offset(0.06)
        @test PG._within_budget(limits, 1, idx[1])
        @test !PG._within_budget(limits, 1, offset(0.12))
        @test PG._motion_cost(limits, 1, offset(0.12)) ≈ 1.44
    end
    @testset "Invalid inputs preserve the original index" begin
        for kw in ((;max_strain=-0.1), (;max_strain=[0.1,1.]), (;max_strain=NaN),
                   (;max_angle=[0.,pi]), (;max_angle=true), (;max_displacement=-0.1),
                   (;max_displacement=[Inf,NaN]), (;movement_weight=-1.),
                   (;movement_weight=Inf), (;movement_weight=true))
            idx = fresh()
            @test_throws ArgumentError PG.avoid_collisions!(idx, pivots; kw...)
            @test_throws ArgumentError PG.relax_laminae!(idx; samples_per_section=3, kw...)
            @test idx[1] === patch && idx[2] === wall
        end
        for kw in ((;max_strain=[0.1]), (;max_displacement=[]), (;max_angle=[0.]))
            @test_throws DimensionMismatch PG.avoid_collisions!(fresh(), pivots; kw...)
            @test_throws DimensionMismatch PG.relax_laminae!(fresh(); samples_per_section=9, kw...)
        end
    end
end
