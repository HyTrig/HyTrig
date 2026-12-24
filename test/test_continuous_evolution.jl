module TestContinuousEvolution
using Test
include("../src/hgtmc.jl")
using .HgtMc

@testset "HGT bouncing ball" begin
    path = joinpath(@__DIR__, "../examples/hgt/small_examples/bouncing_ball.json")
    @test read_game_type(path) == "HGT"
    game, conditions, queries, _ = parse_hgt_game(path)
    results = [check_query(game,conditions,q) for q in queries]
    @test first.(results) == [false,true,true]
    # The ball bounces until the time limit. It is not blocked when it leaves the floor.
    @test count_nodes(results[2][2]) == 10
    @test max_time(results[2][2]) == 100
end
end
