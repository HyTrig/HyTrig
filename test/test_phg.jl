module TestPHG
using Test, JSON3
include("../src/hgtmc.jl")
using .HgtMc

const examples = joinpath(@__DIR__, "../examples/phg")
const example_files = filter(endswith(".json"), readdir(examples; join=true))
const sample = read(joinpath(examples, "jump.json"), String)

agent(name) = (; name)
place(name="endloc"; flow="x == 0", invariant="") = (; name, flow, invariant)
edge(target="endloc", owner="A"; source="home", action="go", guard="", jump="") =
    (; source, target, agent=owner, action, guard, jump)

"A game that starts in `home`. `conditions` are the other termination conditions."
function game(queries...; vars=["x" => "x == 0"], agents=["A"], flow="x == 1", inv="",
              more=[], edges=[], time="2", conditions...)
    home = (; name="home", initial=true, flow, invariant=inv)
    return parse_phg_text(JSON3.write((;
        game_type="PHG", agents=agent.(agents), actions=[(; name="go")],
        variables=[(; name, constraint) for (name, constraint) in vars],
        locations=Any[home, more...], edges, queries=[(; formula) for formula in queries],
        termination_conditions=(; time_bound=time, conditions...))))
end
problem(parsed) = parsed[1:3]

@testset "Guarded roots are independent of query order" begin
    for (gt, lt) in ((">", "<"), (">=", "<="))
        p = "(x*y $gt 1 && x > 10)"
        q = "(x*y $lt 1 && x < 0)"
        query(a, b) = "!(($a || $b) && x < 1 && y < 0 && y > -2 && y < -1/2)"
        for order in ((p, q), (q, p)), y in ("", "y == -1")
            g, t, queries = problem(game(query(order...), query(reverse(order)...);
                vars=["x" => "", "y" => y], max_steps=0))
            @test first(check_queries(g, t, queries)) == [false, false]
            @test all(f -> first(check_query(g, t, f)) === false, queries)
        end
    end
end

@testset "Exact jump depths" begin
    for limits in (", \"max_steps\": 1, \"min_time\": \"1/2305843009213693952\"",
                   ", \"min_time\": \"1/2305843009213693952\"", ", \"max_steps\": $(typemax(Int))")
        source = replace(sample, "\"time_bound\": \"2\"" => "\"time_bound\": 2" * limits)
        g, t, qs = problem(parse_phg_text(source))
        bound = jump_bound(g, t)
        answers = first(check_queries(g, t, qs))
        if startswith(limits, ", \"max_steps\": 1,")
            @test bound.depth == 1
            @test answers == [true, false]
        else
            @test bound isa PHG_Failure && bound.status == :too_complex
            @test all(a -> a isa PHG_Failure && a.status == :too_complex, answers)
        end
    end
end

@testset "PHG parser" begin
    for file in example_files
        phg, conditions, queries, texts = parse_phg_game(file)
        @test read_game_type(file) == "PHG"
        @test phg isa PHG_Game && conditions isa PHG_Termination_Conditions
        @test !isempty(queries) && length(queries) == length(texts)
    end
    # The game is the tuple of the paper. Termination conditions are separate.
    @test fieldnames(PHG_Game) == (:locations, :initial_location, :initial_valuation, :agents, :actions, :edges)

    # No constant is rounded, also if it is a JSON number
    tiny = "1.0000000000000000001e-3"
    for bound in (tiny, "\"$tiny\"")
        source = replace(sample, "\"time_bound\": \"2\"" => "\"time_bound\": $bound")
        @test parse_phg_text(source)[2].time_limit == 10000000000000000001 // big(10)^22
    end

    for change in ["x^2 >=" => "sin(x) >=", "x^2 +" => "x^-1 +", "x^2 +" => "x^1.5 +", "x^2 +" => "1/x +",
                   "1/3" => "1/0", "x^2 >=" => "bogus >=", "\"time_bound\": \"2\"" => "\"time_bound\": \"-1\"",
                   "\"time_bound\": \"2\"" => "\"max_steps\": \"2\"",
                   "\"time_bound\": \"2\"" => "\"time_bound\": \"2\", \"max_steps\": \"-1\"",
                   "\"time_bound\": \"2\"" => "\"time_bound\": \"2\", \"min_time\": \"0\"",
                   "\"time_bound\": \"2\"" => "\"time_bound\": \"2\", \"moves\": \"2\"",
                   "x == 1" => "x' == 1", "x^2 >=" => "x' >=", "<<A>>" => "<<Z>>", "<<A>> F" => "<<A>> F <<A>> F",
                   "\"action\": \"go\"" => "\"action\": \"bad\"", "\"agent\": \"A\"" => "\"agent\": \"Z\"",
                   "\"flow\"" => "\"ode\"", "\"initial\": true" => "\"initial\": false",
                   "\"initial\": false" => "\"initial\": true",
                   "\"name\": \"A\"" => "\"name\": \"A\", \"triggers\": []"]
        @test occursin(first(change), sample)
        @test_throws Exception parse_phg_text(replace(sample, change))
    end

    names = Bindings(["A"], ["home"], ["x", "y"])
    text(formula) = parse_polynomial(formula, names, constraint)
    same(a, b) = string(text(a)) == string(text(b))
    @test same("x == 1 || x == 2 && y == 3", "x == 1 || (x == 2 && y == 3)")
    @test !same("x == 1 || x == 2 && y == 3", "(x == 1 || x == 2) && y == 3")
    @test same("x + y * (x + 1) == 0", "x + (y * (x + 1)) == 0")
    @test same("-x^2 < 0", "-(x^2) < 0") && !same("-x^2 < 0", "(-x)^2 < 0")
    @test same("x - 1 - y == 0", "(x - 1) - y == 0")
    @test text("") isa Truth && text("").value
    @test_throws ParseError game("  ")
    @test_throws ArgumentError game("true"; agents=["A\n"])
end

@testset "Large exponents" begin
    names = Bindings(["A"], ["home"], ["x"])
    accepts(text) = try parse_polynomial(text, names, constraint); true catch e; e isa ParseError ? false : rethrow() end
    for text in ("x == 1e999999999", "x == 1e-999999999", "x == 1e99999999999999999999", "x^999999999 == 1", "x^99999999999999999999 == 1")
        @test !accepts(text)
    end
    @test accepts("x == 1e20") && accepts("x == 1.5e-20") && accepts("x^12 == 1")
    @test_throws ParseError parse_rational("1e999999999")
    @test_throws ParseError parse_rational("1e$(typemin(Int))")
    # Numbers can also become large by repeated powers
    answers, _, elapsed = check_queries(problem(game("((10^1000)^1000)^1000 > x"))...; timeout=20)
    @test only(answers).status == :too_complex && elapsed < 10
end

@testset "Failures" begin
    failure = HgtMc.ModelChecker._failure
    RA = HgtMc.ModelChecker.RA
    @test failure(RA.Interrupted()).status == :timeout
    @test failure(RA.Exhausted("deep")).status == :too_complex
    @test failure(ErrorException("bug")).status == :error
    @test_throws InterruptException failure(InterruptException())
end

@testset "Per-game adjacency" begin
    h = first(parse_hgt_game(joinpath(@__DIR__, "../examples/hgt/small_examples/bouncing_ball.json")))
    p = first(parse_phg_game(joinpath(@__DIR__, "../examples/phg/jump.json")))
    for g in (h, p)
        initial = g.initial_location
        other = typeof(g)(g.locations, initial, g.initial_valuation, g.agents, g.actions,
                          empty(g.edges), (g isa HGT_Game ? (g.triggers,) : ())...)
        @test isempty(other.initial_location.edges)
        @test length(initial.edges) == 1
        @test only(initial.edges) === only(g.edges)
        @test other.initial_location === first(other.locations)
    end
end

@testset "Progress and public jump bound" begin
    g, t = parse_phg_text(sample)[1:2]
    @test jump_bound(g, t).depth == 2
    @test_throws ArgumentError jump_bound(g, t; timeout=0)
    @test jump_bound(g, t; timeout=1e-12).status == :timeout
    M = HgtMc.ModelChecker
    c = M.Checker(g, t.state_formula, t.time_limit)
    @test isempty(M._cycle_locations(c, 1))
    @test all(M.RA.isfalse, M.fast_runs(c, typemax(Int)))
    task_local_storage(M.RA.DEADLINE_KEY, 0.0) do
        @test_throws M.RA.Interrupted M.fast_runs(c, 1)
    end
    g, t = game("true"; edges=[edge("home")], max_steps=1)[1:2]
    c = M.Checker(g, t.state_formula, t.time_limit)
    @test M._cycle_locations(c, 1) == [1]
    g, t, q = problem(game("(x^1000)^1000 > 1"; max_steps=0))
    @test first(check_query(g, t, only(q))).status == :too_complex
end

const late = [edge(; guard="x >= 1")]
const goal = [place()]
const branches = [place(), place("bad")]
const idle = game("home", "deadlock", "<<>> F home", "[[A]] G !home"; vars=[], flow="", time="1")

const cases = [
    # Continuous behavior
    game("<<A>> F x^2 == 1", "<<>> G x != 1", "[[A]] F x == 2", "[[]] G (x >= 0 && x <= 2)",
         "!deadlock", "<<>> F deadlock") => [true, false, true, true, true, false],
    game("deadlock", "<<A>> G x == 0", "<<A>> F x > 0"; flow="false") => [true, true, false],
    game("<<>> F x >= 2", "<<>> F deadlock"; inv="x <= 1 || x >= 2") => [false, true],
    game("<<>> F x >= 1", "<<>> F deadlock"; inv="x < 1") => [false, false],
    game("<<>> F x == 0", "deadlock"; inv="false") => [true, true],
    game("<<>> F x == 1", "<<>> G x == 0"; time="0") => [false, true],
    game("<<>> F x*y == 1", "<<>> G x == y"; vars=["x" => "x == 0", "y" => "y == 0"],
         flow="x*y == 1 && x == y") => [true, true],
    # Initial valuation
    game("[[A]] F x == 0", "x >= 0", "home || endloc"; vars=["x" => "0 <= x && x <= 1"], more=goal,
         time="0") => [false, true, true],
    game("y >= x", "y > x"; vars=["x" => "1 <= x && x <= 2", "y" => "y == x^2"]) => [true, false],
    game("x != x"; vars=["x" => "x < 2 && x > 2"]) => [true],
    # Agents move at any time or wait
    game("<<A>> F endloc"; more=goal, edges=[edge(; guard="x > 0")]) => [true],
    game("<<A>> G home", "[[A]] G home", "<<>> G home"; more=goal, edges=[edge()]) => [true, true, false],
    game("<<A>> F (endloc && x == 3/2)", "<<>> F endloc"; more=goal, edges=late) => [true, false],
    game("<<A>> F endloc", "<<>> F x == 1"; more=goal, edges=late, time="1") => [false, true],
    game("<<A>> F endloc"; more=goal, flow="x == 1 || x == -1", edges=[edge(; guard="x == 1")]) => [false],
    game("<<A>> F endloc", "<<>> F endloc"; more=branches, edges=[edge(), edge("bad"; guard="x == 0")]) => [true, false],
    # Ties and nondeterministic edges are adversarial
    game("<<A,B>> F endloc", "<<A>> F endloc", "<<A>> G !bad"; agents=["A", "B"], more=branches,
         edges=[edge(), edge("bad", "B")]) => [true, false, false],
    game("<<A>> F endloc"; more=branches, edges=[late; edge("bad"; guard="x >= 1")]) => [false],
    # Jumps
    game("<<A>> F endloc"; more=[place(; invariant="x < 0")], edges=late) => [false],
    game("<<A>> F (endloc && x == 1)", "<<A>> F endloc"; more=goal,
         edges=[edge(; guard="x >= 1", jump="x' == x^2 || x' == 2")]) => [false, true],
    game("<<A>> F (endloc && x < 2)"; more=goal, edges=[edge(; guard="x >= 1", jump="0 <= x' && x' < 2")]) => [true],
    game("<<A>> F (endloc && x == 3 && y == 2)"; vars=["x" => "x == 2", "y" => "y == 3"], flow="x == 0 && y == 0",
         more=[place(; flow="false")], edges=[edge(; jump="x' == y && y' == x")]) => [true],
    game("<<A>> F (endloc && x == 5 && y == 7)"; vars=["x" => "x == 0", "y" => "y == 7"], flow="x == 0 && y == 0",
         more=[place(; flow="false")], edges=[edge(; jump="x' == 5")]) => [true],
    game("<<A>> F endloc"; more=[place(; flow="x == -1")],
         edges=[late; edge("home"; source="endloc", guard="x <= 0")]) => [true],
    # The state formula ends a play at its first instant, before a simultaneous jump
    game("<<>> F x == 1", "<<>> F x > 1"; state_formula="x == 1") => [true, false],
    game("<<>> F x == 1", "<<>> F x > 1"; state_formula="x > 1") => [true, false],
    game("<<A>> F endloc"; more=goal, edges=late, state_formula="x == 1") => [false],
    game("<<A>> F endloc"; more=goal, edges=late, state_formula="x > 1") => [true],
    game("<<A>> F endloc", "<<A>> F (endloc && x > 0)"; more=[place(; flow="x == 1")], edges=[edge(; jump="x' == 0")],
         state_formula="endloc") => [true, false],
    # The step limit also decides games with instantaneous cycles
    game("<<A>> F endloc", "<<>> G x == 0"; more=goal, edges=[edge()], max_steps="0") => [false, true],
    game("<<A>> F endloc", "<<A>> F (endloc && x == 1)"; more=goal, edges=[edge()], max_steps="1") => [true, true],
    game("<<A>> F endloc"; more=[place("mid"), place()], edges=[edge("mid"), edge(; source="mid")], max_steps="1") => [false],
    game("<<A>> F endloc"; more=[place("mid"), place()], edges=[edge("mid"), edge(; source="mid")], max_steps="2") => [true],
    game("<<A>> F x == 2", "<<A>> F x == 3"; flow="x == 0", edges=[edge("home"; jump="x' == x + 1")],
         max_steps="2") => [true, false],
    parse_phg_text(sample) => [true, false],
    idle => [true, false, true, false],
]

const failures = [
    game("home"; edges=[edge("home")]) => :unsupported,
    game("home"; edges=[edge("home")], min_time="1") => :invalid_min_time,
    game("home"; edges=[edge("home")], min_time="1", moves="2") => :invalid_min_time,
]

@testset "Exact answers" begin
    for (parsed, expected) in cases
        answers, report, _ = check_queries(problem(parsed)...; timeout=100)
        answers == expected || @info "Unexpected answers" parsed[4] expected answers report
        @test answers == expected
    end
end

const MC = HgtMc.ModelChecker

"The formula of all minimum cycle times by its definition, with every return in at most `l` moves."
function all_returns(c)
    l = length(c.data.game.locations)
    never = MC.RA.truth(c.logic, false)
    parts = map(1:l) do target
        fast = [i == target ? MC.RA.compare(c.logic, MC._var(MC._budget(c)), :>) : never for i in 1:l]
        map(1:l) do _
            fast = MC._extend(c, fast)
            MC._not(c, MC.RA.exists(c.logic, collect(1:MC._d(c)), fast[target]))
        end
    end
    return MC._and(c, reduce(vcat, parts)...)
end

"The answers with `steps` jumps. All formulas that are not needed are removed after every step if `trim` is set."
function step_answers(name, steps; trim=false)
    game, conditions, queries = parse_phg_game(joinpath(examples, "$name.json"))
    conditions = PHG_Termination_Conditions(conditions.time_limit, steps, conditions.state_formula, nothing, nothing)
    c = MC.Checker(game, conditions.state_formula, conditions.time_limit; seconds=100)
    return map(queries) do query
        trim && (c.logic.trim_at = 0)
        MC._decide(c, query, MC.jump_bound(c, conditions), conditions)
    end
end

@testset "Larger games" begin
    @test step_answers("water_tank", 2) == [false, false, false]
    @test step_answers("water_tank", 3) == step_answers("water_tank", 3; trim=true) == [true, true, false]
    @test first(check_queries(problem(parse_phg_game(joinpath(examples, "two_rooms.json")))...; timeout=100)) == [false, false]
    # A location is entered with different values by different edges and by the start
    parsed = game("<<A>> F x == 5", "<<A>> F x == 6", "<<A>> F (x == 2 && y == 1)"; vars=["x" => "x == 0", "y" => "y == 0"],
                  flow="x == 0 && y == 0", edges=[edge("home"; guard="x == 0", jump="x' == 5"), edge("home"; guard="x == 5", jump="x' == 2 && y' == 1")],
                  max_steps="2")
    @test first(check_queries(problem(parsed)...; timeout=100)) == [true, false, true]
end

@testset "Minimum cycle times" begin
    ring = [place("mid"; flow="x == 1"), place("end"; flow="x == 2")]
    slow(source, target; guard="x >= 1") = edge(target; source, guard, jump="x' == 0")
    games = [
        problem(game("home"; more=ring, edges=[slow("home", "mid"), slow("mid", "home"), slow("mid", "end"), slow("end", "home")])),
        problem(game("home"; more=ring, edges=[slow("home", "mid"), slow("mid", "mid"; guard="x >= 1/2"), slow("mid", "end")])),
        problem(game("home"; more=ring, edges=[slow("home", "mid"), slow("mid", "end")])),
        problem(game("home"; more=ring, edges=[slow("home", "home"; guard="x >= 0"), slow("home", "mid"), slow("mid", "home")])),
        problem(parse_phg_text(sample)),
    ]
    for (phg, conditions, _) in games
        c = MC.Checker(phg, conditions.state_formula, conditions.time_limit; seconds=100)
        f, g = MC.no_fast_return(c), all_returns(c)
        different = MC._or(c, MC._and(c, f, MC._not(c, g)), MC._and(c, g, MC._not(c, f)))
        @test MC.RA.isfalse(MC.RA.exists(c.logic, MC._budget(c), different))
    end
end

@testset "Inconclusive answers and minimum time" begin
    for (parsed, status) in failures
        answers, _, _ = check_queries(problem(parsed)...; timeout=100)
        @test only(answers).status == status
    end
    # Without queries only the bound on the number of jumps is computed
    for (name, depth) in ("clock_game" => 8, "alarm_relay" => 20, "two_rooms" => 10, "water_tank" => 18)
        game, conditions = parse_phg_game(joinpath(examples, "$name.json"))[1:2]
        answers, report, _ = check_queries(game, conditions, Strategy_Formula[]; timeout=100)
        @test isempty(answers) && occursin("depth $depth from min_time with moves", report)
    end
    # Without a claim the exact minimum cycle time is used
    answers, report, _ = check_queries(problem(parse_phg_text(sample))...; timeout=100)
    @test answers == [true, false] && occursin("depth 2 from minimum cycle time 3", report)
    @test first(check_queries(problem(idle)...; timeout=100)) == [true, false, true, false]
    # The time limit holds for queries that take much longer
    hard = parse_phg_game(joinpath(examples, "alarm_relay.json"))
    answers, _, elapsed = check_queries(problem(hard)...; timeout=2)
    @test all(a -> a isa PHG_Failure && a.status == :timeout, answers) && elapsed < 10
    @test check_query(idle[1], idle[2], idle[3][1]; timeout=100)[1] == true
    @test_throws ArgumentError check_queries(problem(idle)...; timeout=0)
end

end
