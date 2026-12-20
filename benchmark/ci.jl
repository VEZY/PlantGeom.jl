# Exercise scene assembly without loading a renderer or downloading fixtures.
include("scene_ownership.jl")
const SUITE = SCENE_OWNERSHIP_SUITE

const CI_INPUT = joinpath(@__DIR__, "..", "test", "files", "coffee.opf")
SUITE["read_opf"] = @benchmarkable read_opf($CI_INPUT) samples=20 evals=1
