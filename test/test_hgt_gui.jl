module TestHgtGui
using Test, JSON3, QML, DataStructures
include("../src/hgtmc.jl")
using .HgtMc
include("../gui/gui.jl")

const examples = joinpath(@__DIR__, "../examples/hgt")
const example_files = [joinpath(folder, file) for (folder, _, files) in walkdir(examples) for file in files if endswith(file, ".json")]
const bouncing_ball = joinpath(examples, "small_examples/bouncing_ball.json")

"Poll the running verification until it ends and return its response."
function wait_for_results()
    response = ""
    @test timedwait(() -> (response = hgt_poll(); !isempty(response)), 60; pollint=0.01) == :ok
    return JSON3.read(response)
end

assignments(model) = [(x.variable, x.expression) for x in _assignments(model)]

"Everything of a problem that the checker uses. Locations and edges refer to each other."
function canonical(problem)
    game, conditions, _, texts = problem
    edges = [(e.start_location.name, e.target_location.name, e.guard, e.decision, collect(e.jump)) for e in game.edges]
    locations = [(l.name, l.invariant, collect(l.flow)) for l in game.locations]
    triggers = [(agent, get(game.triggers, agent, [])) for agent in game.agents]
    return repr((locations, game.initial_location.name, collect(game.initial_valuation), game.agents, game.actions,
                 edges, triggers, conditions, texts))
end

"A game that is loaded into the editor. The flow of `x` is `flow`."
function load_game(; flow="1", queries=["<<A>> F l1", "<<B>> F l1", "x == 0"], time_bound="5")
    source = JSON3.write((; game_type="HGT", agents=[(; name="A"), (; name="B")], actions=[(; name="go"), (; name="stay")],
        variables=[(; name="x", expression="0"), (; name="y", expression="x + 1")],
        locations=[(; name="l0", initial=true, invariant="true",
                      flow=[(; variable="x", expression=flow), (; variable="y", expression="y")]),
                   (; name="l1", initial=false, invariant="true", flow=[])],
        edges=[(; source="l0", target="l1", agent="A", action="go", guard="x > 0.5",
                  jump=[(; variable="y", expression="y"), (; variable="x", expression="y")]),
               (; source="l1", target="l0", agent="B", action="stay", guard="true", jump=[])],
        triggers=[(; agent="A", trigger="x >= 1"), (; agent="B", trigger="x >= 2")],
        queries=[(; formula) for formula in queries],
        termination_conditions=(; time_bound, max_steps="3", state_formula="false")))
    mktempdir() do folder
        path = joinpath(folder, "game.json")
        write(path, source)
        @test hgt_load(path) == ""
    end
end

struct FailedWrite end
function Base.write(io::IO, ::FailedWrite)
    write(io, "partial")
    error("simulated disk failure")
end

@testset "Safe saves, metadata and numbers" begin
    mktempdir() do dir
        path = joinpath(dir, "saved.json")
        write(path, "original")
        @test !isempty(_write_file(() -> FailedWrite(), path))
        @test read(path, String) == "original"
        @test readdir(dir) == ["saved.json"]
        @test hgt_load(bouncing_ball) == ""
        @test hgt_save(path) == ""
        @test get(JSON3.read(read(path, String)), "description", nothing) == JSON3.read(read(bouncing_ball, String)).description
        hgt_clear()
        @test !haskey(hgt_document(), "description")
        @test hgt_is_closed("1e-6", 0)
        @test !hgt_is_closed("Inf", 0)
        @test !hgt_is_closed("1/0", 0)
        for flow in (0.000001, "0.000001", "1e-6")
            load_game(; flow)
            @test hgt_save(path) == ""
            @test first(parse_hgt_game(path)).initial_location.flow[:x] == Const(1e-6)
        end
    end
    load_game()
    @test hgt_verify() == ""
    @test wait_for_results().status == "done"
    @test all(isnothing, hgt_tree)
    @test hgt_set_tree(0)
    @test isempty(hgt_tree[1].branches[1].action_nodes[1].branches)
    @test hgt_down_tree(0, 0) && !isempty(hgt_branch_list)
    @test hgt_down_tree(0, 0) && hgt_up_tree()
end

@testset "Load and save" begin
    mktempdir() do folder
        for (i, file) in enumerate(example_files)
            @test hgt_load(file) == ""
            path = joinpath(folder, "game $i é%.json")
            @test hgt_save("file://" * path) == ""
            @test canonical(parse_hgt_game(path)) == canonical(parse_hgt_game(file))
        end
    end
    # Errors are reported
    @test hgt_save(joinpath(@__DIR__, "no such folder", "game.json")) != ""
end

@testset "A failed load keeps the game" begin
    load_game()
    before = _hgt_source()
    text = read(bouncing_ball, String)
    mktempdir() do folder
        path = joinpath(folder, "game.json")
        @test hgt_load(path) != ""
        for (content, message) in ("{" => "", "[]" => "not a Hybrid Game", replace(text, "\"HGT\"" => "\"PHG\"") => "not a Hybrid Game",
                                   replace(text, "\"queries\"" => "\"query\"") => "queries",
                                   replace(text, "\"max_steps\"" => "\"steps\"") => "max_steps",
                                   replace(text, "\"trigger\"" => "\"condition\"") => "trigger")
            write(path, content)
            @test occursin(message, hgt_load(path)) && !isempty(hgt_load(path))
            @test _hgt_source() == before
        end
    end
end

@testset "Names" begin
    load_game()
    for name in ("F", "G", "min", "sin", "true", "deadlock", "A", "go", "x", "l0", "", "1a", "a-b", "a b")
        @test !hgt_name_available(name)
    end
    @test hgt_name_available("z") && hgt_name_available("F1")
end

@testset "Fields" begin
    load_game()
    @test _get_valuation_string(Valuation(:x => 0.999999, :y => -1.999999)) == "x = 1.0,\ny = -2.0"
    @test hgt_is_formula("x + 1", "expression") && !hgt_is_formula("z", "expression")
    @test hgt_is_formula("x > 1", "constraint") && hgt_is_formula("l0 && x>-1", "state") && !hgt_is_formula("l2", "state")
    @test hgt_is_formula("<<A>> F l0", "strategy") && !hgt_is_formula("<<Z>> F l0", "strategy")
    @test hgt_is_closed("1/2", Int32(0)) && !hgt_is_closed("x", Int32(0)) && hgt_is_closed("x", Int32(1)) && !hgt_is_closed("y", Int32(1))
end

@testset "Renamed and removed elements" begin
    load_game()
    references() = [(e.source, e.target, e.agent, e.action) for e in hgt_edge_list]
    hgt_rename("agent", "A", "C")
    @test references() == [("l0", "l1", "C", "go"), ("l1", "l0", "B", "stay")]
    @test [t.agent for t in hgt_trigger_list] == ["C", "B"]
    hgt_rename("action", "stay", "wait")
    hgt_rename("location", "l0", "home")
    @test references() == [("home", "l1", "C", "go"), ("l1", "home", "B", "wait")]
    hgt_rename("variable", "y", "z")
    @test assignments(hgt_location_list[1].flow) == [("x", "1"), ("z", "z")]
    @test assignments(hgt_edge_list[1].jump) == [("z", "z"), ("x", "y")]
    hgt_removed("variable", "z")
    @test assignments(hgt_location_list[1].flow) == [("x", "1")] && assignments(hgt_edge_list[1].jump) == [("x", "y")]
    hgt_removed("agent", "C")
    hgt_removed("location", "l1")
    hgt_removed("action", "go")
    @test references() == [("home", "", "", ""), ("", "home", "B", "wait")]
    @test [t.agent for t in hgt_trigger_list] == ["", "B"]
    # An action may have the name of a location. Only the renamed kind changes
    load_game()
    hgt_edge_list[1].action = "l1"
    hgt_rename("location", "l1", "end")
    @test references()[1] == ("l0", "end", "A", "l1")
end

@testset "Verification" begin
    load_game()
    @test hgt_verify() == ""
    @test hgt_verify() == "A check is already running."
    response = wait_for_results()
    @test response.status == "done" && response.results == ["true", "false", "true"]
    @test hgt_results_current() && hgt_poll() == ""
    # Move in the first tree
    @test !hgt_set_tree(7) && !hgt_set_tree(-1) && !hgt_up_tree() && !hgt_down_tree(0, 0)
    @test hgt_save_tree(tempname()) != ""
    @test hgt_set_tree(0) && length(hgt_branch_list) == 1
    @test !hgt_up_tree() && !hgt_down_tree(5, 0) && !hgt_down_tree(0, 5) && !hgt_down_tree(-1, 0)
    @test hgt_down_tree(0, 0) && hgt_up_tree()
    mktempdir() do folder
        path = joinpath(folder, "a tree.md")
        @test hgt_save_tree(path) == "" && startswith(read(path, String), "<<A>> F l1: true")
        @test hgt_save_trees(path) == "" && occursin("<<B>> F l1: false", read(path, String))
        @test hgt_save_tree(joinpath(folder, "missing", "tree.md")) != ""
    end
    # A new verification forgets the displayed tree and the old answers
    @test hgt_verify() == ""
    @test current_query == -1 && isempty(hgt_tree) && isempty(hgt_branch_list) && !hgt_up_tree()
    @test wait_for_results().status == "done"
    # Changes make the results obsolete
    hgt_query_list[1].formula = "<<B>> F l0"
    @test !hgt_results_current()
    @test hgt_verify() == ""
    hgt_query_list[1].formula = "<<A>> F l1"
    @test wait_for_results().status == "changed" && isempty(hgt_tree)
    # So does another game
    @test hgt_verify() == ""
    load_game()
    @test isnothing(hgt_run[]) && hgt_poll() == "" && !hgt_results_current()
end

@testset "Games that cannot be verified" begin
    load_game()
    hgt_location_list[1].invariant = "x >"
    @test occursin("location 'l0'", hgt_verify()) && isnothing(hgt_run[])
    load_game()
    hgt_edge_list[2].agent = ""
    @test occursin("edge 2", hgt_verify())
    load_game(queries=[])
    @test occursin("query", hgt_verify())
    hgt_clear()
    @test isempty(hgt_edge_list) && hgt_models["time_bound"] == "" && hgt_verify() != ""
    # A flow without a solution makes only the queries that need it inconclusive
    load_game(flow="x^2 + 1", queries=["x == 0", "<<B>> F x < 0"])
    @test hgt_verify() == ""
    response = wait_for_results()
    @test response.status == "done" && response.results[1] == "true" && occursin("no solution", response.results[2])
    @test hgt_set_tree(0) && !hgt_set_tree(1)
end

@testset "Verification in the background" begin
    # Takes minutes. Every poll returns soon, and the check can be cancelled
    load_game(queries=fill("<<B>> F y < 0", 50), time_bound="1000000")
    hgt_location_list[1].flow = JuliaItemModel([QHGTFlow("x", "cos(100 * y)"), QHGTFlow("y", "1")])
    @test hgt_verify() == ""
    hgt_poll()
    longest = maximum(@elapsed(hgt_poll()) for _ in 1:20)
    @test longest < 1
    run = hgt_run[]
    @test !istaskdone(run.task)
    hgt_cancel()
    @test hgt_poll() == ""
    @test timedwait(() -> istaskdone(run.task), 10; pollint=0.01) == :ok
    @test hgt_verify() == ""
    hgt_cancel()
end

end
