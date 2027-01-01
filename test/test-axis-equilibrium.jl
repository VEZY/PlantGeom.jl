@testset "Full-load gravity equilibrium and material volumes" begin
    pts=[(1.,0.,0.)]
    cfg=(;sections=2,width=.03,height=.03,mass=1.,elastic_modulus=2.e8,
           shear_modulus=7.e7,mode=:gravity,solver=:equilibrium,gravity=9.81)
    @test axis_interval_volumes(pts;sections=2,width=.03,height=.03)≈[.0009]
    lateral=[(0.,0.,.5),(.3,.4,.5)]
    @test axis_interval_volumes(lateral;sections=2,width=[.03,.04],height=.02)≈[.0003,.00035]
    @test_throws ArgumentError axis_interval_volumes(pts;sections=0,width=1,height=1)
    @test_throws DimensionMismatch axis_interval_volumes(pts;sections=2,width=[1,2],height=1)
    @test_throws DomainError axis_interval_volumes(pts;sections=2,width=0,height=1)
    @test_throws ArgumentError axis_interval_volumes([pts;pts];sections=1,width=1,height=1)
    @test_throws ArgumentError bend_axis(pts;cfg...,mode=:vpalm)
    @test_throws ArgumentError bend_axis(pts;cfg...,solver=:bad)
    @test_throws ArgumentError bend_axis(pts;cfg...,maxiter=0)
    @test_throws DomainError bend_axis(pts;cfg...,tolerance=0.)
    @test_throws ErrorException bend_axis(pts;cfg...,maxiter=1)
    @test_throws ErrorException bend_axis(pts;cfg...,angle_limit=1.e-14,maxiter=2)
    # A single cell has one constant tangent. Its mean end rotation under
    # a uniform vertical load is -mg L² cos(theta)/(12EI).
    q=bend_axis(pts;cfg...,npoints=2)
    theta=last(q.elevation)
    EI=cfg.elastic_modulus*PlantGeom._beam_section(2,.03,.03,100).ix
    @test abs(theta+cfg.gravity*cos(theta)/(12EI))<=1.e-9
    @test q.equilibrium.residual<=1.e-9
    @test q.equilibrium.iterations>1
    @test bend_axis(pts;cfg...,npoints=2,steps=400).points==q.points
    free=bend_axis(pts;cfg...,gravity=0.,rest_elevation=u->-.2u)
    @test free.equilibrium.iterations==1
    @test last(free.elevation)≈-.2*(1-1/198)
    normal=bend_axis(pts;cfg...,npoints=301)
    scaled=bend_axis(pts;cfg...,mass=2.,elastic_modulus=4.e8,npoints=301)
    @test normal.points≈scaled.points
    @test sum(norm,diff(normal.points))≈1.
    @test all(iszero,normal.twist)
    small=bend_axis(pts;cfg...,mass=1.e-5,npoints=301,tolerance=1.e-13)
    @test last(small.points)[3]≈-1.e-5*cfg.gravity/(8EI) rtol=2.e-5
    # Opposite lateral eccentricity must reverse the induced roll.
    left=bend_axis(pts;cfg...,mass_left=.03,lever_arm=.1)
    right=bend_axis(pts;cfg...,mass_right=.03,lever_arm=.1)
    @test left.twist[end]>0
    @test left.twist≈-right.twist atol=1e-10
    @test left.points≈right.points
    @test left.equilibrium.residual<=1.e-9
    @test all(v->v'v≈I,left.frames)
end

@testset "Physical default and compatibility of previous bending conventions" begin
    inputs = (;sections=2, width=.03, height=.03, mass=.9, elastic_modulus=2.e8,
              shear_modulus=7.e7, gravity=9.81)
    pts = [(.5,.5,.5), (1.,1.,1.)]
    q = bend_axis(pts; inputs...)
    @test q.equilibrium.residual <= 1.e-9
    @test q == bend_axis(pts; inputs..., mode=:gravity)
    @test q == bend_axis(pts; inputs..., solver=:equilibrium)
    @test q == bend_axis(pts; inputs..., mode=:gravity, solver=:equilibrium)
    @test q == bend_axis(pts; inputs..., steps=1)
    @test bend_axis(pts; inputs..., rest_elevation=u->-.2u).equilibrium.residual <= 1.e-9
    @test bend_axis(pts; inputs..., normal_offset=.01, mass_left=.02).equilibrium.residual <= 1.e-9
    for mode in (:gravity, :balanced, :vpalm)
        old = bend_axis(pts; inputs..., mode, solver=:incremental)
        @test !haskey(old, :equilibrium)
        @test old.points != q.points
        if mode === :gravity
            @test old == bend_axis(pts; inputs..., solver=:incremental)
        else
            @test old == bend_axis(pts; inputs..., mode)
            @test_throws ArgumentError bend_axis(pts; inputs..., mode, solver=:equilibrium)
        end
    end
    for path in ([(.4,0.,0.),(.8,.3,0.)], [(.4,0.,0.),(.3,0.,.1)])
        legacy = @test_logs (:warn, r"legacy mode=:balanced") bend_axis(path; inputs...)
        @test legacy == bend_axis(path; inputs..., mode=:balanced)
        @test_throws ArgumentError bend_axis(path; inputs..., mode=:gravity)
        @test_throws ArgumentError bend_axis(path; inputs..., solver=:equilibrium)
        @test_throws ArgumentError bend_axis(path; inputs..., rest_elevation=identity)
        @test_throws ArgumentError bend_axis(path; inputs..., normal_offset=.01)
    end
    @test_throws ErrorException bend_axis(pts; inputs..., maxiter=1)
    @test_throws ErrorException bend_axis(pts; inputs..., mode=:gravity, maxiter=1)
end
