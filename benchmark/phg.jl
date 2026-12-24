# Run with julia --project=. benchmark/phg.jl
# One line per query with times and the largest stage. See PHG.md for the measured results.
# The families must be decided; the three larger examples get EXAMPLE_TIMEOUT seconds each.
using JSON3
include("../src/hgtmc.jl")
using .HgtMc

const TIMEOUT = 100
const EXAMPLE_TIMEOUT = 40

"A game from `start` to `goal` with `d` variables, or a loop on `start` if `loop` is set."
function instance(; d=1, degree=1, agents=1, coalition=1, edges=0, uncertain=false, jump="", loop=false,
                  time="1/2", body="goal", conditions...)
    names = ["x$i" for i in 1:d]
    flow = join([uncertain ? "($x >= 1 && $x <= 2)" : "$x == 1" for x in names], " && ")
    locations = [(; name="start", initial=true, flow), (; name="goal", initial=false, flow)]
    # The edges belong to the agents in turn
    arcs = [(; source="start", target=loop ? "start" : "goal", agent="A$(mod1(i, agents))", action="go",
             guard="x1^$degree >= 1/4", jump) for i in 1:edges]
    team = join(["A$i" for i in 1:coalition], ",")
    return JSON3.write((;
        game_type="PHG", agents=[(; name="A$i") for i in 1:agents], actions=[(; name="go")],
        variables=[(; name, constraint="$name == 0") for name in names], locations, edges=arcs,
        termination_conditions=(; time_bound=time, conditions...), queries=[(; formula="<<$team>> F $body")]))
end

clock = read(joinpath(@__DIR__, "../examples/phg/clock_game.json"), String)
families = [
    "linear" => instance(; body="x1 == 1/4"),
    "couple" => instance(; d=2, uncertain=true, body="x1 == 1/4"),
    "square" => instance(; degree=2, body="x1^2 == 1/4"),
    "quartic" => instance(; degree=4, time="1", body="x1^4 == 1/4"),
    "action" => instance(; edges=1),
    "environment" => instance(; edges=1, coalition=0),
    "pair" => instance(; edges=2, agents=2, coalition=2),
    "opponent" => instance(; edges=2, agents=2),
    "outcomes" => instance(; edges=2, jump="0 <= x1' && x1' < 1"),
    "steps1" => instance(; edges=1, loop=true, body="x1 >= 3", jump="x1' == x1 + 1", max_steps="1"),
    "steps2" => instance(; edges=1, loop=true, body="x1 >= 3", jump="x1' == x1 + 1", max_steps="2"),
    "steps4" => instance(; edges=1, loop=true, body="x1 >= 3", jump="x1' == x1 + 1", max_steps="4"),
    "jump" => read(joinpath(@__DIR__, "../examples/phg/jump.json"), String),
    "clock" => clock,
]
# Expected results follow from the generated instances, independently of results.csv.
# All targets are reachable except the unowned jump and the two short step limits.
const EXPECTED = Dict(
    "linear" => [true], "couple" => [true], "square" => [true], "quartic" => [true],
    "action" => [true], "environment" => [false], "pair" => [true], "opponent" => [true],
    "outcomes" => [true], "steps1" => [false], "steps2" => [false], "steps4" => [true],
    "jump" => [true, false], "clock" => [true, true], "two_rooms" => [false, false])

measure(args...; timeout) = HgtMc.ModelChecker._check_queries(args...; timeout)

function rows(io, name, game, conditions, parse_ms, result)
    depth = result.bound isa PHG_Failure ? "" : result.bound.depth
    for (i, answer) in enumerate(result.answers)
        query_ms = isempty(result.query_seconds) ? "" : round(1000result.query_seconds[i]; digits=3)
        text = replace(string(answer), "," => ";", '\n' => " ")
        println(io, join((name, length(game.initial_valuation), length(game.locations), length(game.edges),
            length(game.agents), conditions.time_limit, parse_ms, round(1000result.bound_seconds; digits=3),
            depth, i, query_ms, result.largest_stage, text), ","))
    end
end

function verify_answers(name, answers)
    answers == EXPECTED[name] || error("Unexpected answers for $name: $answers, expected $(EXPECTED[name])")
    return nothing
end

function main()
    println(stderr, "Julia ", VERSION, " / ", Sys.ARCH, " / ", Sys.cpu_info()[1].model)
    foreach(parse_phg_text ∘ last, families) # warm every JSON shape
    parse_times = Float64[]
    problems = map(families) do (_, source)
        elapsed = @elapsed problem = parse_phg_text(source)
        push!(parse_times, round(1000elapsed; digits=3))
        problem[1:3]
    end
    # Compile the checker once, so that the times below do not include compilation
    check_queries(problems[1]...)
    examples = [name => parse_phg_game(joinpath(@__DIR__, "../examples/phg/$name.json"))[1:3]
                for name in ("two_rooms", "water_tank", "alarm_relay")]
    wall = @elapsed reports = [measure(problem...; timeout=TIMEOUT) for problem in problems]
    example_reports = [measure(problem...; timeout=EXAMPLE_TIMEOUT) for (_, problem) in examples]

    # Print even failed bounds before signalling a benchmark regression.
    println("family,variables,locations,edges,agents,time_bound,parse_ms,bound_ms,depth,query,query_ms,largest_stage,result")
    for ((name, _), (game, conditions, _), parse_ms, result) in zip(families, problems, parse_times, reports)
        rows(stdout, name, game, conditions, parse_ms, result)
    end
    for ((name, (game, conditions, _)), result) in zip(examples, example_reports)
        rows(stdout, name, game, conditions, "", result)
    end
    for ((name, _), result) in zip(families, reports)
        verify_answers(name, result.answers)
    end
    for ((name, _), result) in zip(examples, example_reports)
        haskey(EXPECTED, name) && verify_answers(name, result.answers)
    end
    println(stderr, "wall=$wall")
end

abspath(PROGRAM_FILE) == (@__FILE__) && main()
