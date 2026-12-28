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
        balanced = bend_axis(points; inputs...)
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
        inputs = (sections=5, width=d, height=d, mass=0.0, gravity=g,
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
        limited = bend_axis(straight; inputs..., steps=1, angle_limit=0.001,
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
