module TestHgt
using Test
using JSON3
include("../src/hgtmc.jl")
using .HgtMc

"""
Check `queries` on a game with one action `go` and return the results. Locations are
`name => (invariant, flow)` with the first one initial, edges are
`(source, target, agent, jump)` and triggers are `agent => trigger`.
"""
function check(queries...; variables, agents, locations, edges=[], triggers=[], state_formula="false",
               time_bound="3", max_steps="5")
    assignments(list) = [(; variable, expression) for (variable, expression) in list]
    data = (;
        game_type="HGT",
        agents=[(; name) for name in agents],
        actions=[(; name="go")],
        variables=[(; name, expression) for (name, expression) in variables],
        locations=[(; name, initial=i == 1, invariant, flow=assignments(flow))
            for (i, (name, (invariant, flow))) in enumerate(locations)],
        edges=[(; source, target, agent, action="go", guard="true", jump=assignments(jump))
            for (source, target, agent, jump) in edges],
        triggers=[(; agent, trigger) for (agent, trigger) in triggers],
        queries=[(; formula) for formula in queries],
        termination_conditions=(; time_bound, max_steps, state_formula)
    )
    game, conditions, parsed, _ = parse_hgt_text(JSON3.write(data))
    return Bool[check_query(game, conditions, query)[1] for query in parsed]
end

const MOVING = ["x" => "1"]

@testset "Location atoms" begin
    @test check("l0", "!l0", "l1", "<<A>> F l1"; variables=["x" => "0"], agents=["A"],
        locations=["l0" => ("true", MOVING), "l1" => ("true", [])],
        edges=[("l0", "l1", "A", [])], triggers=["A" => "x >= 1"]) == [true, false, false, true]
end

@testset "Flow in another order than the variables" begin
    @test check("<<A>> F x >= 2", "<<A>> F y >= 2"; variables=["x" => "0", "y" => "0"], agents=["A"],
        locations=["l0" => ("true", ["y" => "0.5", "x" => "1"])]) == [true, false]
end

@testset "Agents without triggers" begin
    @test check("<<A>> F x >= 9"; variables=["x" => "0"], agents=["A"],
        locations=["l0" => ("true", MOVING)]) == [false]
end

@testset "Agents with equal triggers" begin
    @test check("<<B>> F y >= 1"; variables=["x" => "0", "y" => "0"], agents=["A", "B"],
        locations=["l0" => ("true", MOVING)], edges=[("l0", "l0", "B", ["y" => "1"])],
        triggers=["A" => "x >= 1", "B" => "x >= 1"]) == [true]
end

@testset "No deadlock if some trigger has an action" begin
    @test check("<<A>> G !deadlock"; variables=["x" => "0"], agents=["A", "B"],
        locations=["l0" => ("x <= 1", MOVING), "l1" => ("true", [])], edges=[("l0", "l1", "B", [])],
        triggers=["B" => "x >= 1", "A" => "x >= 1 && x <= 7"]) == [true]
end

@testset "Duality" begin
    # Both agents can act at x = 1, so the results depend on the order of the triggers
    results = check("[[A]] F y == 1", "<<B>> G y != 1", "[[A]] G y != 2", "<<B>> F y == 2";
        variables=["x" => "0", "y" => "0"], agents=["A", "B"],
        locations=["l0" => ("true", MOVING), "l1" => ("true", [])],
        edges=[("l0", "l1", "A", ["y" => "1"]), ("l0", "l1", "B", ["y" => "2"])],
        triggers=["A" => "x >= 1", "B" => "x >= 1 && x <= 7"], state_formula="y != 0")
    @test results[1] == !results[2]
    @test results[3] == !results[4]
end

@testset "Initial values as expressions" begin
    @test check("x == 0.5 && y == 2 && z == -1"; variables=["x" => "1/2", "y" => "4 * x", "z" => "-1"], agents=["A"],
        locations=["l0" => ("true", [])]) == [true]
end

"Check queries on a game with the single location `l0`."
flowing(queries...; start="0", flow, invariant="true", triggers=[], edges=[], more...) = check(queries...;
    variables=["x" => start], agents=["A"], locations=["l0" => (invariant, ["x" => flow]), "l1" => ("true", [])],
    triggers, edges, more...)

@testset "Rounded differences" begin
    for (delta, expected) in ((0.00004, true), (0.00005, true), (0.000051, false), (-0.000051, false))
        atom = Equal(Var(:x), Const(0.0))
        @test evaluate(atom, Valuation(:x => delta)) == expected
        @test compile_constraint(atom, Dict(:x => 1))([delta]) == expected
    end
    @test flowing("<<>> G x == x + 0.00004", "<<>> F x != x + 0.00004"; flow="1") == [true, false]
    @test flowing("<<>> F x == 0.00008", "<<>> G x < 0.00008"; flow="1", time_bound="0.00004") == [true, false]
    # Only the interval (0.00005, 0.00006) satisfies both strict comparisons.
    @test flowing("<<>> F (x > 0 && x < 0.00011)"; flow="1") == [true]
    @test flowing("<<A>> F l1"; flow="1", time_bound="0.00004",
        triggers=["A" => "x == 0.00008"], edges=[("l0", "l1", "A", [])]) == [true]
end

@testset "Decision timing, ambiguity and branch errors" begin
    location(name, rate) = (; name, initial=name == "start", invariant="true",
        flow=[(; variable="x", expression=rate)])
    edge(action, target, jump=[]; guard="true") = (; source="start", target, agent="A", action, guard, jump)
    function answer(formula; rate="0", others=[], edges=[], trigger="true", actions=["go"])
        source = JSON3.write((; game_type="HGT", agents=[(; name="A")], actions=[(; name) for name in actions],
            variables=[(; name="x", expression="0"), (; name="y", expression="0")],
            locations=[location("start", rate); others], edges, triggers=[(; agent="A", trigger)],
            termination_conditions=(; time_bound=1, max_steps=3, state_formula="false"), queries=[(; formula)]))
        g, t, q, _ = parse_hgt_text(source)
        return first(check_query(g, t, only(q)))
    end
    increment = [(; variable="x", expression="0"), (; variable="y", expression="y + 1")]
    for (rate, expected) in (("20000", true), ("200000", false))
        @test answer("<<A>> F y >= 2"; rate, trigger="x >= 1", edges=[edge("go", "start", increment)]) == expected
    end
    # Two intervals of 6 microseconds separate successive uses of go.
    alternating = [edge("go", "start", increment; guard="y != 1"), edge("other", "start", increment; guard="y == 1")]
    @test answer("<<A>> F y >= 3"; rate="166666", trigger="x >= 1", edges=alternating, actions=["go", "other"])
    branches = [location("goal", "0"), location("bad", "x*x")]
    @test_throws Evolution_Error answer("<<A>> F goal"; others=branches, edges=[edge("go", "goal"), edge("go", "bad")])
    @test answer("<<A>> F goal"; others=branches, edges=[edge("go", "goal"), edge("go", "bad"; guard="false")])
    invalid = [(; variable="x", expression="1/0")]
    @test_throws Evolution_Error answer("<<A>> F x > 10"; edges=[edge("go", "start", invalid)])
    @test_throws Evolution_Error answer("<<A>> F x > 10"; edges=[edge("go", "start"; guard="1/0 > 0")])
    @test_throws Evolution_Error answer("<<A>> F x > 10"; trigger="1/0 > 0")
    @test_throws Evolution_Error answer("<<A>> F x > 10"; rate="1/0")
    @test_throws Evolution_Error answer("min(1, 1/0) == 1")
    @test_throws Evolution_Error answer("(-1)^0.5 < 0")
    @test answer("<<A>> F goal"; rate="1/0", others=branches, edges=[edge("go", "goal")])
    @test_throws Evolution_Error answer("<<>> G !goal"; others=branches,
        edges=[edge("go", "goal", invalid)])
    @test_throws Evolution_Error answer("<<A>> F goal"; others=branches,
        edges=[edge("go", "bad", [(; variable="x", expression="2")])])
    for bad in (edge("fail", "bad", [(; variable="x", expression="2")]), edge("fail", "bad", invalid))
        for actions in (["fail", "go"], ["go", "fail"])
            choices = [bad, edge("go", "goal")]
            @test answer("<<A>> F goal"; actions, others=branches, edges=choices)
            @test !answer("<<>> G !goal"; actions, others=branches, edges=choices)
        end
    end
end

const BLOCKED = ("deadlock", "<<>> F deadlock", "<<A>> G !deadlock", "[[A]] F deadlock")

@testset "Deadlock at every speed" begin
    for speed in ("0.001", "0.01", "0.1", "1", "3", "200", "100000")
        bound = string(Base.parse(Float64, speed) * 2)
        blocked = flowing(BLOCKED...; flow=speed, invariant="x <= $bound")
        @test blocked == [false, true, false, true]
        @test flowing(BLOCKED...; flow="-$speed", invariant="x >= -$bound") == [false, true, false, true]
        # Time passes if the bound is only touched or not reached
        @test flowing(BLOCKED...; flow="-$speed", invariant="x <= 0") == [false, false, true, false]
        @test flowing(BLOCKED...; flow="0", invariant="x <= 0") == [false, false, true, false]
        # An action at the bound prevents the deadlock
        @test flowing(BLOCKED...; flow=speed, invariant="x <= $bound", triggers=["A" => "x >= $bound"],
                      edges=[("l0", "l1", "A", [])]) == [false, false, true, false]
    end
end

@testset "Deadlock at the start" begin
    @test flowing(BLOCKED...; start="2", flow="1", invariant="x <= 2") == [true, true, false, true]
    @test flowing(BLOCKED...; start="3", flow="1", invariant="x <= 2") == [true, true, false, true]
    @test flowing(BLOCKED...; start="2", flow="-1", invariant="x <= 2") == [false, false, true, false]
    # The flow starts tangentially to the bound and then leaves or enters it
    tangent(sign) = check(BLOCKED...; variables=["x" => "0", "y" => "0"], agents=["A"],
        locations=["l0" => ("x <= 0", ["x" => "y", "y" => sign])])
    @test tangent("1") == [true, true, false, true]
    @test tangent("-1") == [false, false, true, false]
    action = (triggers=["A" => "true"], edges=[("l0", "l1", "A", [])])
    @test flowing(BLOCKED...; start="2", flow="1", invariant="x <= 2", action...) == [false, false, true, false]
end

@testset "Deadlock where the game ends" begin
    # The bound is reached exactly at the time limit, with the last step or when the state formula holds
    @test flowing(BLOCKED...; flow="1", invariant="x <= 3") == [false, true, false, true]
    @test flowing(BLOCKED...; flow="1", invariant="x <= 3.01") == [false, false, true, false]
    @test flowing(BLOCKED...; flow="1", invariant="x <= 2", state_formula="x >= 2") == [false, true, false, true]
    @test flowing(BLOCKED...; flow="1", invariant="x <= 2", state_formula="x >= 1") == [false, false, true, false]
    @test flowing(BLOCKED...; start="2", flow="1", invariant="x <= 2", max_steps="0") == [true, true, false, true]
    @test flowing(BLOCKED...; flow="1", invariant="x <= 2", max_steps="0") == [false, false, true, false]
end

@testset "Deadlock after an action" begin
    # The trigger was satisfied before the bound is reached. If its agent waits, it cannot act anymore.
    @test flowing(BLOCKED...; flow="1", invariant="x <= 2", triggers=["A" => "x >= 1"],
                  edges=[("l0", "l1", "A", [])]) == [false, false, true, true]
    @test check("<<>> F deadlock", "<<A>> F deadlock", "<<A>> G !deadlock"; variables=["x" => "0"], agents=["A"],
        locations=["l0" => ("true", MOVING), "l1" => ("x <= 1", MOVING)], edges=[("l0", "l1", "A", [])],
        triggers=["A" => "x >= 1"]) == [false, true, true]
end

@testset "Conditions that hold for an instant" begin
    @test flowing("<<>> F x*x == 0", "<<>> F x^2 <= 0", "<<>> G x*x > 0"; start="-1", flow="1") == [true, true, false]
    # Two changes within one step of the solver
    @test flowing("<<>> F (x-1)*(x-1.1) < 0", "<<>> F (x > 1 && x < 1.0005)", "<<>> G !(x >= 1 && x <= 1.001)"; flow="1") ==
        [true, true, false]
    @test flowing("<<>> F x == 50000", "<<>> F (x > 50000 && x < 50001)"; flow="100000") == [true, true]
    @test flowing("<<>> F abs(x) == 0", "<<>> F max(x, -x) <= 0", "<<>> F sin(x) == -1"; start="-2", flow="1") == [true, true, true]
    # A trigger and an invariant that touch their bounds
    @test flowing("<<A>> F l1", "<<A>> G l0"; start="-1", flow="1", triggers=["A" => "x*x == 0"],
                  edges=[("l0", "l1", "A", [])]) == [true, true]
    @test flowing("<<>> F deadlock", "<<>> F x >= 1"; start="-1", flow="1", invariant="x*x >= 0") == [false, true]
    @test flowing("<<>> F deadlock", "<<>> F x >= 1"; start="-1", flow="1", invariant="x*x > 0") == [true, false]
end

@testset "Unreliable flows" begin
    # x = 1 / (1 - t) has no value from time 1 on
    explode(query; more...) = flowing(query; start="1", flow="x*x", more...)
    for query in ("<<>> F x < 0", "<<>> G x > 0", "[[A]] F x < 0", "<<>> F deadlock")
        @test_throws Evolution_Error explode(query)
    end
    # Answers that are decided before remain correct
    @test explode("<<>> F x > 5") == [true]
    @test explode("<<>> G x < 5") == [false]
    @test explode("<<>> F x < 0"; time_bound="0.9") == [false]
    @test explode("<<>> F deadlock"; invariant="x <= 7") == [true]
    @test explode("<<A>> G x < 9"; triggers=["A" => "x >= 3"], edges=[("l0", "l1", "A", [])]) == [true]
    @test_throws Evolution_Error flowing("<<>> F x > 9"; start="1", flow="1/(x-1)")
    @test occursin("location l0", try explode("<<>> F x < 0"); "" catch e; sprint(showerror, e) end)
end

@testset "Cancelled verification" begin
    game, conditions, queries, _ = parse_hgt_game(joinpath(@__DIR__, "../examples/hgt/small_examples/bouncing_ball.json"))
    calls = Ref(0)
    @test check_query(game, conditions, queries[2]; pause=() -> calls[] += 1)[1]
    @test calls[] > 4
    @test_throws InterruptException check_query(game, conditions, queries[2]; pause=() -> throw(InterruptException()))
    # There is no event between entry and the horizon. Cancellation must still work.
    source = JSON3.write((; game_type="HGT", agents=[(; name="A")], actions=[(; name="go")],
        variables=[(; name="x", expression="0"), (; name="y", expression="0")],
        locations=[(; name="home", initial=true, invariant="true",
            flow=[(; variable="x", expression="cos(100*y)"), (; variable="y", expression="1")])],
        edges=[], triggers=[], queries=[(; formula="<<A>> F false")],
        termination_conditions=(; time_bound="100", max_steps="1", state_formula="false")))
    game, conditions, queries, _ = parse_hgt_text(source)
    calls[] = 0
    @test_throws InterruptException check_query(game, conditions, only(queries);
        pause=() -> ((calls[] += 1) > 1 && throw(InterruptException())))
end

const MC = HgtMc.ModelChecker

@testset "Remainders and subdivision cancellation" begin
    a = MC.Enclosure(1.0, 1.1, 1.0, 1.0)
    b = MC.Enclosure(2.0, 2.1, 1.0, 1.0)
    @test rem(a, b) == a
    @test rem(MC.Enclosure(5.0), b).slope_low == -2.0
    @test !isfinite(rem(b, a).slope_low)
    g = first(parse_hgt_game(joinpath(@__DIR__, "../examples/hgt/small_examples/bouncing_ball.json")))
    location = MC.compile_location(g.initial_location, Constraint[], variable_indices(g.initial_valuation))
    run = MC.Flow_Run(location, valuation_to_vector(g.initial_valuation), 1.0)
    MC._step!(run)
    run.pause = () -> throw(InterruptException())
    run.divisions = 1023
    @test_throws InterruptException MC._enclose(run, first(location.conditions), 0.0, 1.0)
end

@testset "Enclosures" begin
    names = [:x, :y]
    index = Dict(:x => 1, :y => 2)
    bindings = Bindings([], [], ["x", "y"])
    # Points are x(s) = x + s dx and y(s) = y + s dy for s in [0, 1]
    for text in ("x + y", "x - y * 2", "x * y", "x / y", "x^2", "x^3", "x^0", "x^(-1)", "x^0.5", "2^x", "-x", "abs(x)", "sin(x)", "cos(x)",
                 "tan(x)", "cot(x)", "min(x, y)", "max(x, y)", "x % 2", "x % y", "(x * y - 1)^2 / (x^2 + 1)")
        f = only(MC.compile_enclosures([HgtMc.parse(text, bindings, expression)], index))
        g = only(HgtMc.compile_expressions([HgtMc.parse(text, bindings, expression)], index))
        for (x, dx) in ((-1.5, 0.25), (0.5, 0.25), (0.25, 3.0), (-1.0, 2.0), (2.5, 0.0)), (y, dy) in ((1.0, 0.5), (-2.0, 1.5), (3.0, -4.0))
            bounds = f(MC.Enclosure[MC.Enclosure(minmax(x, x + dx)..., dx, dx), MC.Enclosure(minmax(y, y + dy)..., dy, dy)])
            values = map(0:0.05:1) do s
                try g([x + s * dx, y + s * dy]) catch e; e isa DomainError ? NaN : rethrow() end
            end
            inside(v) = isnan(v) || bounds.low - 1e-9 <= v <= bounds.high + 1e-9
            slopes = diff(values) ./ 0.05
            @test all(inside, values) && all(v -> !isfinite(v) || bounds.slope_low - 1e-6 <= v <= bounds.slope_high + 1e-6, slopes)
        end
    end
end

const SAMPLE = """
{"game_type": "HGT", "agents": [{"name": "A"}, {"name": "B"}], "actions": [{"name": "go"}, {"name": "up"}],
 "variables": [{"name": "x", "expression": "1"}, {"name": "y", "expression": "2 * x"}],
 "locations": [{"name": "l0", "initial": true, "invariant": "x <= 5", "flow": [{"variable": "x", "expression": "1"}, {"variable": "y", "expression": "x"}]},
               {"name": "l1", "initial": false, "invariant": "", "flow": []}],
 "edges": [{"source": "l0", "target": "l1", "agent": "A", "action": "go", "guard": "", "jump": [{"variable": "x", "expression": "0"}, {"variable": "y", "expression": "1"}]}],
 "triggers": [{"agent": "A", "trigger": "x >= 2"}], "queries": [{"formula": "<<A>> F l1"}],
 "termination_conditions": {"time_bound": "3", "max_steps": "5", "state_formula": "deadlock"}}"""

@testset "Invalid files" begin
    game, _, _, texts = parse_hgt_text(SAMPLE)
    @test game.initial_location.name == :l0 && collect(values(game.initial_valuation)) == [1, 2] && texts == ["<<A>> F l1"]
    @test parse_hgt_text(replace(SAMPLE, "\"3\"" => "3", "\"5\"" => "5"))[2].max_steps == 5
    message(change) = try
        parse_hgt_text(replace(SAMPLE, change)); ""
    catch e
        e isa ArgumentError ? e.msg : rethrow()
    end
    for (change, expected) in [
            ("\"HGT\"" => "\"PHG\"") => "game_type",
            ("\"agent\": \"A\", \"trigger\"" => "\"agent\": \"C\", \"trigger\"") => "undeclared agent 'C'",
            ("\"agent\": \"A\", \"action\"" => "\"agent\": \"C\", \"action\"") => "undeclared agent 'C'",
            ("\"action\": \"go\"" => "\"action\": \"stop\"") => "undeclared action 'stop'",
            ("\"target\": \"l1\"" => "\"target\": \"l2\"") => "undeclared location 'l2'",
            ("\"source\": \"l0\"" => "\"source\": \"l2\"") => "undeclared location 'l2'",
            ("\"initial\": true" => "\"initial\": false") => "exactly one location must be initial, found 0",
            ("\"initial\": false" => "\"initial\": true") => "exactly one location must be initial, found 2",
            ("{\"variable\": \"y\", \"expression\": \"x\"}" => "{\"variable\": \"x\", \"expression\": \"x\"}") => "'x' more than once",
            ("{\"variable\": \"y\", \"expression\": \"1\"}" => "{\"variable\": \"x\", \"expression\": \"1\"}") => "'x' more than once",
            ("{\"variable\": \"y\", \"expression\": \"1\"}" => "{\"variable\": \"z\", \"expression\": \"1\"}") => "undeclared variable 'z'",
            ("{\"name\": \"B\"}" => "{\"name\": \"A\"}") => "more than one agent 'A'",
            ("{\"name\": \"up\"}" => "{\"name\": \"go\"}") => "more than one action 'go'",
            ("{\"name\": \"B\"}" => "{\"name\": \"y\"}") => "'y' is used for an agent and a variable",
            ("{\"name\": \"B\"}" => "{\"name\": \"l1\"}") => "'l1' is used for an agent and a location",
            ("{\"name\": \"B\"}" => "{\"name\": \"F\"}") => "'F' is not a valid name",
            ("{\"name\": \"B\"}" => "{\"nam\": \"B\"}") => "no field \"name\"",
            ("\"2 * x\"" => "\"2 * z\"") => "'z' is not defined",
            ("\"2 * x\"" => "\"x / 0\"") => "not a finite number",
            ("\"x >= 2\"" => "\"x >= \"") => "trigger 1",
            ("\"x <= 5\"" => "\"l1\"") => "location 'l0'",
            ("\"<<A>> F l1\"" => "\"<<C>> F l1\"") => "query 1",
            ("\"<<A>> F l1\"" => "\"A\"") => "query 1",
            ("\"<<A>> F l1\"" => "\"<<A>>\"") => "query 1",
            ("\"3\"" => "\"Inf\"") => "\"time_bound\" must be finite",
            ("\"3\"" => "\"-3\"") => "\"time_bound\" must not be negative",
            ("\"5\"" => "\"5.5\"") => "\"max_steps\" must be an integer",
            ("\"triggers\"" => "\"trigger\"") => "no field \"triggers\"",
            ("\"max_steps\"" => "\"steps\"") => "no field \"max_steps\""]
        @test occursin(first(change), SAMPLE) && occursin(expected, message(change))
    end
end

@testset "Printed formulas mean the same" begin
    names = Bindings(["A", "B"], ["l0"], ["x", "y"])
    parsed(text) = HgtMc.parse(text, names, strategy)
    for text in ("(-x)^2 > 1", "-x^2 > 1", "(1/2)^x > (-3)^2", "x^y^2 > x^(y^2)", "!(x > 1 && y > 1)", "(x > 1 || y > 1) && l0",
                 "!(x > 1 -> y > 1) || deadlock", "abs(x - y) % 2 >= min(x, -y)", "true -> x > 1 -> false",
                 "x > 12345678.25 || x * 0.00000123 < 0.000001", "<<A, B>> F (x > 1 && !(y > 1 || l0))", "[[A]] G !deadlock", "<<>> F x == 1", "[[B]] F x != 1")
        printed = strategy_to_string(parsed(text))
        @test strategy_to_string(parsed(printed)) == printed
        # Both have the same value everywhere
        state, again = parsed(text).formula, parsed(printed).formula
        for x in -2.0:2.0, y in -2.0:2.0, deadlock in (false, true)
            config = Configuration(HGT_Location(:l0, Truth(true), Assignment()), Valuation(:x => x, :y => y), 0.0)
            if startswith(text, "x^y^2") && iszero(x) && y < 0
                # The left-associated power evaluates 0^y first.
                @test_throws DomainError evaluate_state(state, config, deadlock)
                @test_throws DomainError evaluate_state(again, config, deadlock)
            else
                @test evaluate_state(state, config, deadlock) == evaluate_state(again, config, deadlock)
            end
        end
    end
end

@testset "Printed trees" begin
    location = HGT_Location(:l, Truth(true), Assignment())
    config(time) = Configuration(location, Valuation(:x => 1.5), time)
    root = RootNode(config(0.0), 0, Set{Decision}(), [])
    trigger = TriggerNode(root, :A => Greater(Var(:x), Const(1.0)), config(1.0), 0, [])
    decision = DecisionNode(trigger, :A => :go, config(1.0), 1, Set{Decision}(), [])
    push!(root.children, trigger)
    push!(trigger.children, decision)
    push!(decision.children, PropertyNode(decision, config(2.0), 1), FinalNode(decision, config(3.0), 1, true))
    @test (count_nodes(root), depth_of_tree(root), max_time(root)) == (5, 4, 3.0)
    value = "Valuation: {x = 1.5   }\n\n"
    @test print_tree(root) == """
        0- RootNode  l - # Children: 1
        $value\t1- TriggerNode l - Time: 1.0 - Agent: A - Trigger: (x > 1.0) - # Children: 1
        \t$value\t\t2- DecisionNode l - Time: 1.0 - Agent: A - Action: go - # Children: 2
        \t\t$value\t\t\t3- PropertyNode - l - Time: 2.0
        \t\t\t$value\t\t\t3- Deadlock - l - Time: 3.0
        \t\t\t$value"""
    @test startswith(print_tree(root, "<<A>> F x > 2", true), "<<A>> F x > 2: true\n0- RootNode")
    @test count("***", print_trees([root, root], ["a", "b"], [true, false])) == 54
end

@testset "Command line" begin
    game(flow) = JSON3.write((; game_type="HGT", agents=[(; name="A")], actions=[(; name="go")],
        variables=[(; name="x", expression="1")],
        locations=[(; name="l", initial=true, invariant="true", flow=[(; variable="x", expression=flow)])],
        edges=[], triggers=[], queries=[(; formula="x == 1"), (; formula="<<A>> F x < 0")],
        termination_conditions=(; time_bound="3", max_steps="5", state_formula="false")))
    mktempdir() do folder
        function run_cli(name, content)
            file = joinpath(folder, name)
            write(file, content)
            command = `$(Base.julia_cmd()) --project=$(dirname(@__DIR__)) $(joinpath(@__DIR__, "..", "hytrig_cli.jl")) $file`
            local output, error = IOBuffer(), IOBuffer()
            local process = run(pipeline(ignorestatus(command); stdin=IOBuffer("n\n"), stdout=output, stderr=error))
            return process.exitcode, String(take!(output)), String(take!(error))
        end
        # x' = x^2 has no solution beyond time 1. Only the query that needs it is inconclusive
        inconclusive = @async run_cli("a game.json", game("x^2"))
        invalid = @async run_cli("invalid.json", replace(game("1"), "\"true\"" => "\"x >\""))
        code, output, _ = fetch(inconclusive)
        @test code == 0
        @test occursin("(x == 1.0): true", output)
        @test occursin("<<A>> F (x < 0.0): inconclusive", output) && occursin("no solution", output)
        code, _, error = fetch(invalid)
        @test code == 2 && startswith(error, "HyTrig: ")
        code, _, error = run_cli("unknown.json", """{"game_type":"other"}""")
        @test code == 2 && occursin("Unknown game_type", error)
    end
end

end
