# Run from HyTrig with julia --project=. review/reproduce.jl
# Print both results so that a fix can be checked without changing the regular test suite.
using JSON3
include("../src/hgtmc.jl")
using .HgtMc

function show_case(label, expected, actual)
    println(label, "   expected ", expected, "   observed ", actual)
    @assert actual == expected
end

function check_phg()
    # Both formulas fail at x = -1/2, y = -1. Only the order of the disjuncts differs.
    p = "(x*y > 1 && x > 10)"
    q = "(x*y < 1 && x < 0)"
    query(a, b) = (; formula="!(($a || $b) && x < 1 && y < 0 && y > -2 && y < -1/2)")
    source = JSON3.write((; game_type="PHG", agents=[(; name="A")], actions=[], edges=[],
        variables=[(; name="x"), (; name="y")], locations=[(; name="home", initial=true)],
        termination_conditions=(; time_bound=1, max_steps=0), queries=[query(p, q), query(q, p)]))
    game, conditions, queries, _ = parse_phg_text(source)
    show_case("PHG batch", [false, false], first(check_queries(game, conditions, queries)))
    show_case("PHG separate calls", [false, false], [first(check_query(game, conditions, f)) for f in queries])

    # A single jump suffices and there is no cycle. Any positive cycle bound is valid.
    sample = read(joinpath(@__DIR__, "../examples/phg/jump.json"), String)
    source = replace(sample, "\"time_bound\": \"2\"" =>
        "\"time_bound\": 2, \"max_steps\": 1, \"min_time\": \"1/2305843009213693952\"")
    @assert sample != source
    game, conditions, queries, _ = parse_phg_text(source)
    answers, _, _ = check_queries(game, conditions, queries)
    show_case("PHG depth", 1, jump_bound(game, conditions).depth)
    show_case("PHG jump", [true, false], answers)
end

function check_hgt()
    location(name, rate) = (; name, initial=name == "start", invariant="true",
        flow=[(; variable="x", expression=rate)])
    edge(action, target, jump=[]) = (; source="start", target, agent="A", action, guard="true", jump)
    function answer(formula; rate="0", others=[], edges=[], trigger="true", actions=["go"])
        source = JSON3.write((; game_type="HGT", agents=[(; name="A")], actions=[(; name) for name in actions],
            variables=[(; name="x", expression="0"), (; name="y", expression="0")],
            locations=[location("start", rate); others], edges, triggers=[(; agent="A", trigger)],
            termination_conditions=(; time_bound=1, max_steps=3, state_formula="false"), queries=[(; formula)]))
        game, conditions, queries, _ = parse_hgt_text(source)
        try
            return first(check_query(game, conditions, only(queries)))
        catch e
            e isa Evolution_Error || rethrow()
            return "inconclusive"
        end
    end
    # Round the difference once. The first query stays false and the second catches a short interval.
    show_case("HGT rounded comparison", false, answer("<<A>> F x != x + 0.00004"; rate="1"))
    show_case("HGT strict interval", true, answer("<<A>> F (x > 0 && x < 0.00011)"; rate="1"))
    increment = [(; variable="x", expression="0"), (; variable="y", expression="y + 1")]
    show_case("HGT repeated action after 0.00005 s (paper)", true,
        answer("<<A>> F y >= 2"; rate="20000", trigger="x >= 1", edges=[edge("go", "start", increment)]))
    show_case("HGT nonfinite jump", "inconclusive",
        answer("<<A>> F x > 10"; edges=[edge("go", "start", [(; variable="x", expression="1/0")])]))
    branches = [location("goal", "0"), location("bad", "x*x")]
    show_case("HGT ambiguous decision", "inconclusive",
        answer("<<A>> F goal"; others=branches, edges=[edge("go", "goal"), edge("go", "bad")]))
    choices = [edge("fail", "bad", [(; variable="x", expression="2")]), edge("go", "goal")]
    for actions in (["fail", "go"], ["go", "fail"])
        show_case("HGT action order $actions", true, answer("<<A>> F goal"; actions, others=branches, edges=choices))
    end
end

check_phg()
check_hgt()
