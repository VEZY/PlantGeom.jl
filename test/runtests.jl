using CairoMakie
using Bonito
using Test
using ReferenceTests
using Documenter # for doctests
using Colors, ColorSchemes
using GeometryBasics
using StaticArrays
using MultiScaleTreeGraph
using LinearAlgebra
using Tables
using Unitful
using PlantGeom
using PlantSimEngine

# Several historical fixtures are referenced as `files/...`; make their base
# explicit so the suite behaves the same under Pkg.test and Kaimon.
cd(@__DIR__)

@testset "Read OPF" begin
    include("test-refmesh.jl")
end

@testset "OPF files" begin
    include("test-read_opf.jl")
    include("test-read_gwa.jl")
    include("test-write_gwa.jl")
    include("test-write_opf.jl")
    include("test-write_opf-growth-roundtrip.jl")
end

@testset "OPS files" begin
    include("test-read_ops_file.jl")
    include("test-read_ops.jl")
    include("test-read_ops_gwa.jl")
    include("test-write_ops.jl")
end

include("test-write-cache-sanitization.jl")
include("test-scene-placement.jl")
include("test-scene-ground.jl")
include("test-scene-ownership.jl")
include("test-scene-direct.jl")
include("test-scene-refresh.jl")
include("test-source-owner-map.jl")
include("test-scene-units.jl")
include("test-botanical.jl")
include("test-botanical-foliage.jl")
include("test-botanical-fruits.jl")
include("test-botanical-bark.jl")
include("test-botanical-scans.jl")
include("test-botanical-uv.jl")
include("test-botanical-glb.jl")

@testset "Makie recipes" begin
    include("test-makie-recipes.jl")
    include("test-ground-shadows.jl")
end

using RecipesBase
using Plots # Add this dependency because else the tests on plot recipes return an error (I don't know why)
@testset "Plots.jl recipes" begin
    include("test-plots-recipe.jl")
end

include("test-simplify_geometry.jl")
include("test-extrusion-mesh.jl")
include("test-axis-bending.jl")
include("test-procedural-geometry.jl")
include("test-normal-orientation.jl")
include("test-manual-transform-helpers.jl")
include("test-transformation-matrix.jl")
include("test-explicit-terrain-reconstruction.jl")
include("test-reconstruction-numeric-aliases.jl")
include("test-procedural-visual-regression.jl")
include("test-growth-api.jl")
include("test-prototype-api.jl")
include("test-leaves.jl")
include("test-leaf-guides.jl")
include("test-compound.jl")
include("test-detect-blade.jl")
include("test-detect-compound.jl")
include("test-drawing-guides.jl")
include("test-organ-library.jl")
include("test-organ-mesh-builder.jl")
include("test-lamina-metrics.jl")
include("test-geometry-convention.jl")
include("test-topology-reconstruction.jl")
include("test-amap-reconstruction-core.jl")
include("test-amap-visual-regression.jl")
include("test-growth-plantsimengine-ext.jl")
include("test-growth-plantsimengine-run.jl")

@testset "Meshes interop" begin
    include("test-meshes-interop.jl")
end

if VERSION >= v"1.10"
    # Some formating changed in Julia 1.10, e.g. @NamedTuple instead of NamedTuple.
    @testset "Doctests" begin
        DocMeta.setdocmeta!(PlantGeom, :DocTestSetup, :(using PlantGeom; using MultiScaleTreeGraph; using Bonito); recursive=true)

        # Testing the doctests, i.e. the examples in the docstrings marked with jldoctest:
        doctest(PlantGeom; manual=false)
    end
end
