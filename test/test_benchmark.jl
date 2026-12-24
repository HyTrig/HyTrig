module TestBenchmark
using Test
include("../benchmark/phg.jl")

@testset "Benchmark correctness and failed bounds" begin
    @test_throws ErrorException verify_answers("jump", [false, true])
    @test isnothing(verify_answers("jump", [true, false]))
    g, t, queries, _ = parse_phg_game(joinpath(@__DIR__, "../examples/phg/jump.json"))
    result = measure(g, t, queries; timeout=1e-12)
    io = IOBuffer()
    rows(io, "jump", g, t, "", result)
    lines = split(chomp(String(take!(io))), '\n')
    @test length(lines) == length(queries)
    @test all(line -> occursin("timeout", line) && length(split(line, ',')) == 13, lines)
end
end
