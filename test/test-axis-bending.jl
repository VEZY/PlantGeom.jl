@testset "Axis bending and torsion" begin
    @testset "VPalm 101d03b rank 17, all solver samples" begin
        function fixture(name)
            lines = readlines(joinpath(@__DIR__, "files", "axis_bending", name))
            return [parse.(Float64, split(line, ',')) for line in lines[2:end]]
        end
        stations = fixture("stations.csv")
        expected = fixture("vpalm.csv")
        points = [row[2:4] for row in stations]
        column(i) = [row[i] for row in stations]
        inputs = (
            sections=Int.(column(1)), width=column(5), height=column(6), mass=column(7),
            mass_right=column(8), mass_left=column(9), lever_arm=column(10),
            initial_twist=column(11), elastic_modulus=column(12), shear_modulus=column(13),
        )
        historical = bend_axis(points; inputs..., mode=:vpalm)
        @test historical.station_indices == [1, 34, 68, 84, 100]
        @test historical.clipped == (bending=0, torsion=2)
        @test length(historical.points) == length(expected) == 100
        for (i, row) in pairs(expected)
            actual = [historical.s[i], historical.points[i]..., historical.elevation[i],
                      historical.azimuth[i], historical.twist[i]]
            @test actual ≈ row[2:8] atol=1e-10 rtol=0
        end
        balanced = bend_axis(points; inputs..., mode=:balanced)
        @test all(x -> isapprox(x, deg2rad(4)), balanced.twist)
        @test all(p -> iszero(p[2]), balanced.points)
        @test balanced.clipped == (bending=0, torsion=0)
        for beam in (historical, balanced)
            segments = diff(beam.points)
            @test iszero(first(beam.points))
            @test length(segments) == 99
            @test sum(norm, segments) ≈ 3.847796015326346
            @test norm.(segments) ≈ diff(beam.s)
            @test all(f -> f' * f ≈ I && det(f) ≈ 1, beam.frames)
            @test all(i -> beam.frames[i+1][:, 1] ≈ normalize(segments[i]), eachindex(segments))
        end
    end

    @testset "Distributed torque and interval mass conservation" begin
        # A horizontal circular beam, one load step and a virtually rigid
        # bending response isolate torsion. For constant torque density t,
        # twist(s) = t * (L*s - s^2/2) / (G*J).
        L, d, g, G, arm = 1.8, 0.02, 9.81, 3e8, 0.07
        inputs = (mode=:balanced, sections=5, width=d, height=d, mass=0.0, gravity=g,
                  lever_arm=arm, shear_modulus=G, elastic_modulus=1e25, steps=1)
        J = PlantGeom._beam_section(5, d, d, 100).polar
        @test J ≈ π * d^4 / 32 rtol=0.005
        beam = bend_axis([(L, 0, 0)]; inputs..., mass_left=0.6)
        t = 0.6 * g * arm / L
        exact = [t * (L * s - s^2 / 2) / (G * J) for s in beam.s]
        @test beam.twist ≈ exact rtol=1e-12
        @test iszero(beam.twist[1])
        @test iszero(beam.clipped.torsion)
        # Input knots deliberately fall inside output segments.
        cuts = [0.004, 0.21, 0.53, 0.532, 1.0]
        stations = [(L * s, 0, 0) for s in cuts]
        loads = 0.6 .* diff([0; cuts])
        split_load = bend_axis(stations; inputs..., mass_left=loads)
        @test split_load.twist ≈ exact rtol=1e-12
        mirrored = bend_axis(stations; inputs..., mass_right=loads)
        @test mirrored.twist ≈ -exact rtol=1e-12
        # Concentrating load near the tip changes its moment about the base.
        tip_load = bend_axis([(0.9 * L, 0, 0), (L, 0, 0)]; inputs..., mass_left=[0.0, 0.6])
        @test tip_load.twist[end] ≈ 0.6 * g * arm * (0.95 * L) / (G * J) rtol=1e-12

        # Use the same nonuniform partition for bending under a uniform load.
        E = 5e10
        whole = bend_axis([(L, 0, 0)]; inputs..., mass=0.6, elastic_modulus=E)
        split_beam = bend_axis(stations; inputs..., mass=loads, elastic_modulus=E)
        @test split_beam.points ≈ whole.points rtol=1e-12
        @test whole.points[end][3] ≈ -0.6 * g * L^3 / (8 * E * (J / 2)) rtol=0.001
    end

    @testset "Frames, clipping and geometry integration" begin
        inputs = (sections=2, width=0.04, height=0.02, mass=0.5,
                  elastic_modulus=2e9, shear_modulus=3e8, npoints=31)
        straight = [(0.5, 0.5, 0.5), (1.0, 1.0, 1.0)]
        free = bend_axis(straight; inputs..., gravity=0.0, initial_twist=0.3)
        @test free.points[end] ≈ [1.0, 1.0, 1.0]
        @test all(x -> x ≈ 0.3, free.twist)
        loaded = bend_axis(straight; inputs..., mass_left=0.01, lever_arm=0.2)
        @test loaded.points[end][3] < free.points[end][3]
        @test loaded.twist[end] > 0
        profile = circle_section_profile(8; radius=0.01)
        normals = [f[:, 2] for f in loaded.frames]
        mesh = extrude_profile_mesh(profile, loaded.points; path_normals=normals,
                                    close_section=true, torsion=true)
        @test PlantGeom.nvertices(mesh) == 31 * 8
        limited = bend_axis(straight; inputs..., mode=:balanced, steps=1, angle_limit=0.001,
                            mass_left=100.0, lever_arm=0.5)
        @test limited.clipped == (bending=1, torsion=1)
        @test maximum(abs, limited.twist) <= 0.001
    end

    @testset "Input contracts" begin
        inputs = (sections=1, width=0.04, height=0.02, mass=0.5,
                  elastic_modulus=2e9, shear_modulus=3e8)
        axis = [(0.4, 0.0, 0.0)]
        @test_throws ArgumentError bend_axis([(0, 0, 0)]; inputs...)
        @test_throws ArgumentError bend_axis([axis; axis]; inputs...)
        @test_throws ArgumentError bend_axis(axis; inputs..., mode=:invalid)
        @test_throws ArgumentError bend_axis(axis; inputs..., sections=6)
        @test_throws ArgumentError bend_axis(axis; inputs..., npoints=1)
        @test_throws ArgumentError bend_axis(axis; inputs..., section_grid=2)
        @test_throws ArgumentError bend_axis(axis; inputs..., steps=0)
        @test_throws ArgumentError bend_axis(axis; inputs..., initial_twist=NaN)
        @test_throws ArgumentError bend_axis(axis; inputs..., mass=true)
        @test_throws DimensionMismatch bend_axis(axis; inputs..., height=[0.02, 0.03])
        @test_throws DomainError bend_axis(axis; inputs..., angle_limit=0.0)
        @test_throws DomainError bend_axis(axis; inputs..., width=0.0)
        @test_throws DomainError bend_axis(axis; inputs..., shear_modulus=0.0)
        @test_throws DomainError bend_axis(axis; inputs..., mass_right=-0.1)
    end
end

@testset "Gravity in a fixed bending plane and signed lateral offsets" begin
    w = .03
    m, g, G, a, E = .1, 9.8, 1.e7, .1, 1.e12
    section = PlantGeom._beam_section(5,w,w,100)
    C = m*g*a/(G*section.polar)
    F = m*g/(E*section.ix)
    # This first-increment identity uses the undeformed lever arms.
    opts = (;mode=:gravity,solver=:incremental,sections=5,width=w,height=w,
            elastic_modulus=E,shear_modulus=G,lever_arm=a,steps=1)
    for n in (21,81,161), α in (0.,.35,2.4)
        # 1 m horizontal then 1 m at 60 degrees, load on the second interval.
        pts = [(cos(α),sin(α),0.),(1.5cos(α),1.5sin(α),sind(60.))]
        q = bend_axis(pts;opts...,mass=0.,mass_right=[0.,m],npoints=n)
        @test last(q.twist)/C ≈ -1.25 atol=1e-10
        @test iszero(first(q.twist))
        @test maximum(abs(-z[1]*sin(α)+z[2]*cos(α)) for z in q.points)<1e-10
        b = bend_axis(pts;opts...,mass=[0.,m],npoints=n)
        @test abs((last(b.elevation)-π/3)/F+5/6)<1e-4
        @test all(iszero,b.twist)
    end
    axis = [(1.,0.,0.)]
    for k in (1,5,20), t in (-.07,0.,.07), offset in (-a,0.,a)
        x = [(i/k,0.,0.) for i in 1:k]
        q = bend_axis(x;opts...,mass=0.,mass_right=m/k,mass_left=m/k,initial_twist=t,normal_offset=offset)
        @test first(q.twist)≈t
        @test last(q.twist)≈t+C*offset/a*sin(t) atol=1e-10
        @test all(y->iszero(y[2]),q.points)
        @test q.clipped==(bending=0,torsion=0)
        @test sum(norm,diff(q.points))≈1.
    end
    @test_throws ArgumentError bend_axis(axis;opts...,mode=:vpalm,mass=m,normal_offset=a)
    @test_throws ArgumentError bend_axis([(1.,0.,0.),(1.,1.,0.)];opts...,mass=m)
    @test_throws DimensionMismatch bend_axis(axis;opts...,mass=m,normal_offset=[0.,1.])
    @test_throws ArgumentError bend_axis(axis;opts...,mass=m,normal_offset=Inf)
end

@testset "Saint-Venant constant and conservation of rigidity" begin
    J = PlantGeom.torsion_constant
    @test J(5,1,1) ≈ π/32
    @test J(5,1,2) ≈ π/32
    @test J(4,1,1) ≈ J(5,1,1)
    @test J(4,2,1) ≈ π/10
    @test J(2,1,1) ≈ 0.140577014955 rtol=2e-9
    @test J(1,1,sqrt(3)/2) ≈ sqrt(3)/80
    @test J(3,1,.5) ≈ 0.00652241 rtol=1e-5
    @test J(3,1,.5)==J(1,1,.5)
    for k in 1:5
        @test J(k,.012,.02) ≈ J(k,1.2,2)*1e-8 rtol=1e-10
    end
    for z in (0,-1,Inf,NaN,true)
        @test_throws ArgumentError J(2,z,1)
    end
    @test_throws ArgumentError J(6,1,1)
    pts=[(.25,0.,0.),(.7,0.,0.),(1.,0.,0.)]
    cfg=(;sections=[1,2,4],width=[.04,.025,.02],height=[.03,.026,.014],
           mass=.05,mass_left=.1,lever_arm=.25,elastic_modulus=2e9,
           shear_modulus=7e7,mode=:gravity)
    old=bend_axis(pts;cfg...)
    sv=bend_axis(pts;cfg...,torsion_model=:saint_venant)
    @test sv.twist[end]>old.twist[end]>0
    ip=[PlantGeom._beam_section(k,w,h,100).polar for (k,w,h) in zip(cfg.sections,cfg.width,cfg.height)]
    G=cfg.shear_modulus .* ip ./ J.(cfg.sections,cfg.width,cfg.height)
    adj=bend_axis(pts;cfg...,torsion_model=:saint_venant,shear_modulus=G)
    @test adj.twist ≈ old.twist rtol=1e-10
    @test adj.points ≈ old.points rtol=1e-10
    @test_throws ArgumentError bend_axis(pts;cfg...,torsion_model=:unknown)
end

@testset "Off-centre lateral forces" begin
    pts=[(1.,0.,0.)]
    cfg=(;sections=5,width=.03,height=.03,mass=.2,elastic_modulus=2e9,
           shear_modulus=7e7,mode=:gravity)
    a=bend_axis(pts;cfg...,mass_left=.5,mass_right=.5,lever_arm=.25,lateral_offset=.05)
    b=bend_axis(pts;cfg...,mass_left=.4,mass_right=.6,lever_arm=.25)
    @test a.twist[end] < 0
    @test a.twist ≈ b.twist
    @test a.points ≈ b.points
    @test_throws ArgumentError bend_axis(pts;cfg...,lateral_offset=.1,mode=:vpalm)
end

@testset "Prescribed elevation of the unloaded axis" begin
    pts=[(.25,0.,0.),(1.,0.,0.)]
    cfg=(;sections=5,width=.03,height=.03,mass=[.1,.2],elastic_modulus=2e9,
        shear_modulus=7e7,mode=:gravity,npoints=201,steps=12,lever_arm=.2)
    a=bend_axis(pts;cfg...)
    straight=bend_axis(pts;cfg...,rest_elevation=u->0.)
    @test a.points≈straight.points
    @test a.s==straight.s && a.station_indices==straight.station_indices
    @test a.twist==straight.twist
    offset=.24
    rotated=[(x*cos(offset),0.,x*sin(offset)) for (x,_,_) in pts]
    b=bend_axis(pts;cfg...,rest_elevation=u->offset,mass_right=.15)
    c=bend_axis(rotated;cfg...,mass_right=.15)
    @test b.points≈c.points atol=1e-10
    @test b.twist≈c.twist atol=1e-10
    for theta in (-.6,.6)
        profile=u->theta*min(u/.25,1.)
        q=bend_axis(pts;cfg...,gravity=0.,rest_elevation=profile,initial_twist=.14)
        @test all(isapprox.(q.twist,.14))
        @test q.points[end][1]≈.25*sin(theta)/theta+.75*cos(theta) atol=2e-6
        @test q.points[end][3]≈.25*(1-cos(theta))/theta+.75*sin(theta) atol=2e-6
        @test q.elevation[end]≈theta atol=1e-11
        @test all(isapprox.(sqrt.(sum.(abs2,diff(q.points))),diff(q.s);atol=1e-13))
        r=bend_axis(pts;cfg...,mass_left=.1,mass_right=.1,rest_elevation=profile)
        @test all(iszero,r.twist)
        @test r.points[end][3]<q.points[end][3]
        @test r.s==q.s
    end
    for bad in (1.,u->NaN,u->true,u->pi)
        @test_throws ArgumentError bend_axis(pts;cfg...,rest_elevation=bad)
    end
    @test_throws ArgumentError bend_axis(pts;cfg...,mode=:vpalm,rest_elevation=u->0.)
    @test_throws ArgumentError bend_axis(pts;cfg...,mode=:balanced,rest_elevation=u->0.)
end
