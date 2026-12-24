module TestExampleScripts
using Test, JSON3
include("../src/hgtmc.jl")
using .HgtMc

# The generators in examples/scripts need Python 3, which HyTrig itself does not
const python = something(Sys.which("python3"), Sys.which("python"), Some(nothing))
const scripts = joinpath(@__DIR__, "../examples/scripts")
const examples = joinpath(@__DIR__, "../examples/hgt")

"Run a generator with an output file. Returns whether it succeeded and the content of the file."
function generate(script, options...)
    return mktempdir() do folder
        out = joinpath(folder, "game.json")
        command = `$python $(joinpath(scripts, script)) $options --out $out`
        ok = success(pipeline(command; stdout=devnull, stderr=devnull))
        ok && parse_hgt_game(out)
        (ok, isfile(out) ? read(out, String) : "")
    end
end

example(name) = (true, read(joinpath(examples, name), String))

if isnothing(python)
    @info "Skipping the tests of the example scripts, because Python is not installed"
else
    @testset "Cops and robber" begin
        # The options generate the examples again
        for (graph, nodes) in (("cycle", 6), ("cycle", 8), ("comb", 6), ("comb", 8), ("comb", 10), ("star", 7)), speed in (2, 2.5)
            graph == "star" && speed == 2.5 && continue
            @test generate("gen_cop_robber.py", "--graph", graph, "--nodes", nodes, "--cop-speed", speed) ==
                example("cop_robber/$(graph)_$(nodes)_spd_$(speed)_cops_robber.json")
        end
        ok, text = generate("gen_cop_robber.py", "--cops", 0, 2, 4, "--robber", 7, "--robber-speed", 1.5, "--max-steps", 3, "--time-bound", 7)
        game = JSON3.read(text)
        @test ok && length(game.agents) == 4 && game.termination_conditions.max_steps == "3" && game.termination_conditions.time_bound == "7"
        @test !first(generate("gen_cop_robber.py", "--cops", 8)) && !first(generate("gen_cop_robber.py", "--graph", "comb", "--nodes", 7))
        @test !first(generate("gen_cop_robber.py", "--cop-speed", "0.0001"))
        @test !first(generate("gen_cop_robber.py", "--robber-speed", "nan"))
        @test !first(generate("gen_cop_robber.py", "--time-bound", "-1"))
        # The default name has the number of cops
        script = read(joinpath(scripts, "gen_cop_robber.py"), String)
        mktempdir() do folder
            mkpath(joinpath(folder, "scripts"))
            mkpath(joinpath(folder, "hgt/cop_robber"))
            copy = joinpath(folder, "scripts/gen_cop_robber.py")
            write(copy, script)
            run(pipeline(`$python $copy`; stdout=devnull))
            run(pipeline(`$python $copy --cops 0 1 2`; stdout=devnull))
            @test readdir(joinpath(folder, "hgt/cop_robber")) ==
                ["1cop_cycle_8_spd_2.5_cops_robber.json", "3cops_cycle_8_spd_2.5_cops_robber.json"]
        end
    end

    @testset "Highway" begin
        @test generate("gen_highway.py", "--cars", 12, "--lanes", 6, "--seed", 10) == example("highway/highway_12-cars_6-lanes.json")
        ok, text = generate("gen_highway.py", "--cars", 3, "--lanes", 2, "--seed", 1, "--time-bound", 60)
        game = JSON3.read(text)
        @test ok && length(game.agents) == 3 && occursin("2-lane", game.description) && game.termination_conditions.time_bound == "60"
        @test generate("gen_highway.py", "--cars", 3, "--seed", 1) != generate("gen_highway.py", "--cars", 3, "--seed", 2)
        @test length(JSON3.read(last(generate("gen_highway.py"))).agents) == 4
        @test !first(generate("gen_highway.py", "--cars", 1))
        @test !first(generate("gen_highway.py", "--max-steps", "-1"))
    end

    @testset "Volleyball" begin
        small = ("generate_volleyball.py", "--players-per-team", 1, "--target-points", 1, "--triggers", "0.00001")
        @test first(generate(small...))
        # The one-player default receiver is already at the incoming target.
        _, source = generate(small...)
        g = first(parse_hgt_text(source))
        receiver = :T2_A1
        values = copy(g.initial_valuation)
        values[:target_x] = values[:p1_1_x]
        values[:target_y] = values[:p1_1_y]
        values[:hitter] = 1.0
        @test evaluate(last(g.triggers[receiver]), values)
        moves = filter(e -> e.decision == (receiver => :move), g.edges)
        move(v) = only(e for e in moves if evaluate(e.guard, v))
        jump(v) = HgtMc.ModelChecker.discrete_evolution(v, move(v).jump)
        stopped = jump(values)
        @test stopped[:dir_T2_A1_x] == stopped[:dir_T2_A1_y] == 0
        values[:target_x] += 2
        @test !evaluate(last(g.triggers[receiver]), values)
        running = jump(values)
        @test running[:dir_T2_A1_x] == 1 && running[:dir_T2_A1_y] == 0
        @test !first(generate(small..., "--gravity", 0))
        @test !first(generate(small..., "--time-bound", "-1"))
        @test !first(generate(small..., "--ball-position", "1,nan,2"))
        ok, text = generate("generate_volleyball.py", "--players-per-team", 2, "--target-points", 3, "--triggers", 1, 0.5,
                            "--player-speeds", 1, 2, 3, 4, "--ball-position", "1,2,3", "--max-steps", 4, "--time-bound", 9)
        game = JSON3.read(text)
        value(name) = only(x.expression for x in game.variables if x.name == name)
        @test ok && length(game.agents) == 4 && [value("spd_T2_A2"), value("x"), value("z")] == ["4", "1", "3"]
        @test game.termination_conditions.max_steps == "4" && game.termination_conditions.time_bound == "9"
        @test !first(generate("generate_volleyball.py", "--players-per-team", 2)) &&
            !first(generate("generate_volleyball.py", "--players-per-team", 2, "--target-points", 3, "--triggers", 1, "--player-speeds", 1))
    end
end

end
