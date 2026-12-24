module TestPHGGui
using Test, JSON3, QML, DataStructures
include("../src/hgtmc.jl")
using .HgtMc
include("../gui/gui_functions.jl")
include("../gui/phg/phg_gui.jl")

const examples = joinpath(@__DIR__, "../examples/phg")
const example_files = filter(endswith(".json"), readdir(examples; join=true))
const sample = read(joinpath(examples, "jump.json"), String)

# Everything of a problem that the checker uses, without the generated edge names
function canonical(problem)
    game, conditions, queries = problem[1:3]
    edges = [(e.start_location.name, e.target_location.name, e.guard, e.decision, e.jump) for e in game.edges]
    locations = [(l.name, l.invariant, l.flow) for l in game.locations]
    return repr((locations, game.initial_location.name, collect(game.initial_valuation), game.agents,
                 game.actions, edges, conditions, queries))
end

@testset "PHG editor" begin
    for file in example_files
        @test phg_load(file) == ""
        @test canonical(parse_phg_text(JSON3.write(phg_document()))) == canonical(parse_phg_game(file))
        mktempdir() do dir
            path = joinpath(dir, "saved.json")
            @test phg_save(path) == ""
            @test canonical(parse_phg_game(path)) == canonical(parse_phg_game(file))
        end
    end
    @test phg_load(joinpath(examples, "jump.json")) == ""
    @test phg_is_formula("", "constraint") && phg_is_formula("x^2 <= 9", "constraint")
    @test !phg_is_formula("sin(x) > 0", "constraint") && !phg_is_formula("x' > 0", "constraint")
    @test phg_is_formula("x' >= x^2 + 1/3", "jump") && !phg_is_formula("z' >= x", "jump")
    @test phg_is_formula("goal && !deadlock", "state") && !phg_is_formula("goal", "constraint")
    @test phg_is_formula("<<A>> F (goal && x == 4/3)", "strategy") && !phg_is_formula("<<Z>> F goal", "strategy")
    @test phg_is_condition("2e0", "time_bound") && !phg_is_condition("-1", "time_bound") && !phg_is_condition("", "time_bound")
    @test phg_is_condition("", "max_steps") && phg_is_condition("0", "max_steps") && !phg_is_condition("1.5", "max_steps")
    @test phg_is_condition("1/3", "min_time") && !phg_is_condition("0", "min_time")
    @test phg_is_condition("1", "moves") && !phg_is_condition("0", "moves")
    @test !phg_name_available("x") && !phg_name_available("true") && phg_name_available("y")
    phg_rename("agent", "A", "B")
    phg_rename("location", "goal", "finish")
    @test phg_edge_list[1].agent == "B" && phg_edge_list[1].target == "finish"
    phg_removed("agent", "B")
    @test phg_edge_list[1].agent == ""
    # A failed load keeps the current game
    mktemp() do path, io
        write(io, replace(sample, "\"name\": \"A\"" => "\"name\": \"A\", \"triggers\": []"))
        close(io)
        @test occursin("old PHG format", phg_load(path)) && length(phg_edge_list) == 1
    end
    mktempdir() do dir
        path = joinpath(dir, "game.json")
        for key in ("guard", "time_bound", "formula", "flow", "name")
            write(path, replace(sample, repr(key) => repr("typo"); count=1))
            @test !isempty(phg_load(path))
            @test only(phg_edge_list).target == "finish"
        end
        for (kind, name) in (("location", "goal"), ("agent", "A"), ("variable", "x"))
            write(path, replace(sample, repr("go") => repr(name)))
            @test phg_load(path) == ""
            phg_rename(kind, name, "changed")
            @test only(phg_edge_list).action == name
            phg_removed("action", name)
            @test only(phg_edge_list).action == ""
            @test only(phg_edge_list).target == (kind == "location" ? "changed" : "goal")
            @test only(phg_edge_list).agent == (kind == "agent" ? "changed" : "A")
        end
    end
    phg_clear()
    @test isempty(phg_edge_list) && phg_models["time_bound"] == ""
    @test phg_verify("60") != ""
end

@testset "GUI verification" begin
    @test phg_load(joinpath(examples, "jump.json")) == ""
    @test phg_verify("60") == ""
    @test phg_verify("60") != ""
    @test timedwait(() -> istaskdone(phg_task[]), 70) == :ok
    response = JSON3.read(phg_poll())
    @test response.status == "done" && response.results == ["true", "false"]
    @test phg_results_current()
    phg_query_list[1].formula = "<<A>> F goal"
    @test !phg_results_current()
end
end
