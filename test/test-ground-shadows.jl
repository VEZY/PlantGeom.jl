module GroundShadowTests
using Test, CairoMakie
import PlantGeom as PG
import GeometryBasics as GB
import MultiScaleTreeGraph as MTG

function sample_scene()
    root = MTG.Node(MTG.NodeMTG(:/, :Scene, 1, 0), Dict{Symbol,Any}())
    points = GB.Point{3,Float64}[(0,0,2), (1,0,2), (0,1,2)]
    mesh = GB.Mesh(points, [GB.TriangleFace{Int}(1,2,3)])
    geometry = PG.Geometry(ref_mesh=PG.RefMesh("leaf", mesh))
    MTG.Node(2, root, MTG.NodeMTG(:+, :Leaf, 1, 1), Dict{Symbol,Any}(:geometry=>geometry))
    return PG.prepare_scene(root; domain=(-2.,-2.,2.,2.))
end

@testset "PlantViz ground receivers" begin
    s = sample_scene()
    PG.add_ground!(s; nx=1, ny=1, z=1., group="terrace", type="Soil", id=12)
    native = copy(s.face2node)
    version = PG.scene_version(s.mtg)
    fig, axis, p = PG.plantviz(s; ground=:auto, color=RGBAf(1,1,1,0.65))
    @test length(p.plots) == 1
    @test p.face2node[] == native == s.face2node
    @test PG.scene_version(s.mtg) == version
    @test isnothing(s.mtg[:_scene_cache])
    v, f, owners = p.render_vertices[], p.render_faces[], p.render_face2node[]
    @test length(f) == length(owners) > length(native)
    @test count(==(2),owners) == 1
    @test all(c -> c.alpha ≈ 0.65f0, p.render_colors[])
    shade = v[map(c->c.r < 0.8, p.render_colors[])]
    @test !isempty(shade)
    @test all(x->x[3] == 1,shade)
    @test minimum(first,shade) ≈ 0.34 atol=0.045
    @test minimum(x->x[2],shade) ≈ -0.24 atol=0.045
    area = sum(eachindex(f)) do k
        owners[k] == 2 && return 0.
        a,b,c = v[f[k][1]], v[f[k][2]], v[f[k][3]]
        ((b[1]-a[1])*(c[2]-a[2]) - (c[1]-a[1])*(b[2]-a[2])) / 2
    end
    @test area ≈ 16.
    p[:color] = RGBAf(0.5,0.2,0.1,0.7)
    @test minimum(c -> c.r, p.render_colors[]) ≈ 0.36f0
    p[:symbol] = :Soil
    @test length(p.render_faces[]) == 2
    @test all(c -> c.r == 0.5f0, p.render_colors[])
    p[:symbol] = :Leaf
    @test length(p.render_faces[]) == 1
    @test length(p.plots) == 1
end

@testset "Multiple receiver heights and filtered geometry" begin
    s = sample_scene()
    PG.add_ground!(s; nx=2, ny=2, z=0.0)
    PG.add_ground!(s; nx=1, ny=1, z=3.0, group="raised", type="Upper")
    _, _, p = PG.plantviz(s.mtg; ground=:auto, show_scene_boundary=true)
    @test length(p.plots) == 2
    @test last(p.plots) isa Makie.Lines
    @test length(p.ground_ids[]) == 5
    # Only the lower surface is below the leaf. The upper one is never a caster.
    v, colors = p.render_vertices[], p.render_colors[]
    dark = v[map(c->c.r < 0.75, colors)]
    @test !isempty(dark)
    @test all(x->iszero(x[3]),dark)
    @test minimum(first,dark) ≈ 0.68 atol=0.045
    @test minimum(x->x[2],dark) ≈ -0.48 atol=0.045
    @test length(unique(c.r for (x,c) in zip(v,colors) if x[3] == 3)) == 1
    @test all(id->id in p.face2node[], p.render_face2node[])
end

@testset "Display floor without ground cells" begin
    s = sample_scene()
    _, a, base = PG.plantviz(s.mtg; cache=false)
    _, b, p = PG.plantviz(s.mtg; ground=true)
    @test length(p.plots) == length(base.plots)+1
    @test Makie.boundingbox(a.scene) == Makie.boundingbox(b.scene)
    @test p.vertices[] == base.vertices[]
    @test all(v->iszero(v[3]),p.preview_floor[].vertices)
    @test minimum(c->c.r,p.preview_floor[].colors) < 0.8
    @test !only(last(p.plots).plots)[:inspectable][]
    @test !haskey(s.mtg, :_scene_cache)
    @test_throws ArgumentError PG.plantviz(s.mtg; ground=:invalid)
end

@testset "Shadow coverage is independent of triangle count and winding" begin
    ext = Base.get_extension(PG, :PlantGeomMakie)
    points = GB.Point{3,Float64}[(0,0,1), (1,0,1), (0,1,1)]
    single = ext._shadow_map(points, [(1,2,3)], 1:1, 0., -1., 3., 0.)
    both = ext._shadow_map(points, [(1,2,3),(3,2,1)], 1:2, 0., -1., 3., 0.)
    @test any(single.mask)
    @test single.mask == both.mask
    # All coplanar or below the receiver.
    @test !any(ext._shadow_map(points, [(1,2,3)], 1:1, 0., -1., 3., 1.).mask)
end
end
