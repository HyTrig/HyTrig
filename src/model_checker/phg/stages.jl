"""
    stages.jl

The backward induction of `Games/PHG/Check.lean`. A stage assigns to every location a
quantifier-free formula over the valuation `v` and the remaining time `b`. Each quantifier
is eliminated as soon as it is introduced, so every stage is computed once and later stages
substitute it instead of repeating it.

Variables: `v = 1:d`, `b = d+1`, rates `r = d+2:2d+1`, the delay `t = 2d+2`, an opponent's
delay `u = 2d+3`, the values after a jump `w = 2d+4:3d+3`, and four auxiliary times after them.

# Types:
- `Checker`: The translated game with all formulas that do not depend on a query.

# Functions:
- `winning(checker, coalition, op, ψ, depth, max_steps)`: The stage `depth + 1` at the start.
- `fast_runs(checker, moves)`, `no_fast_return(checker)`, `no_fast_run(checker, moves)`: Progress conditions.

# Authors:
-
"""

"""
    Checker(game, stop, time_limit; seconds=Inf)

All formulas of a game that do not depend on a query. Formulas over `(v, r, t)` describe a
residence that entered location `i` with valuation `v` and rate `r`, after delay `t`.
"""
mutable struct Checker
    const logic::RA.Logic
    const data::Game_Data
    const stop::State_Formula
    const compiled::IdDict{Constraint, RA.Formula}
    const rates::Vector{RA.Formula}
    const nonempty::Vector{Bool}
    const mode::Vector{RA.Formula}
    const flow::Vector{Union{Nothing, RA.Formula}}
    const enabled::Vector{Union{Nothing, RA.Formula}}
    const dead::Vector{Union{Nothing, RA.Formula}}
    const at::Dict{Tuple{Int, State_Formula}, RA.Formula}
    const running::Dict{Tuple{Int, Bool}, RA.Formula}
    const segment::Dict{Tuple{Int, Symbol, State_Formula}, RA.Formula}
    const winning::Dict{Tuple{Vector{Agent}, Symbol, State_Formula, Int}, RA.Formula}
    const context::Vector{RA.Formula}
    initial_context::RA.Formula
    const statistics::Dict{String, Int}
end

_d(c::Checker) = c.data.d
_value(c::Checker, i::Int) = i
_budget(c::Checker) = _d(c) + 1
_rate(c::Checker, i::Int) = _d(c) + 1 + i
_delay(c::Checker) = 2_d(c) + 2
_other(c::Checker) = 2_d(c) + 3
_after(c::Checker, i::Int) = 2_d(c) + 3 + i
_auxiliary(c::Checker, k::Int) = 3_d(c) + 3 + k
_rates(c::Checker) = [_rate(c, i) for i in 1:_d(c)]
_afters(c::Checker) = [_after(c, i) for i in 1:_d(c)]
_var(i::Int) = RA.variable(i)

function Checker(game::PHG_Game, stop::State_Formula, time_limit::Rational; seconds::Real=Inf)
    logic = RA.Logic(; seconds)
    data = Game_Data(logic, game)
    d, l = data.d, length(game.locations)
    3d + 7 <= RA.MAX_VARIABLES || throw(ArgumentError("at most $((RA.MAX_VARIABLES - 7) ÷ 3) variables are supported"))
    checker = Checker(logic, data, stop, IdDict(), RA.Formula[], Bool[], RA.Formula[], fill(nothing, l),
                      fill(nothing, length(game.edges)), fill(nothing, l), Dict(), Dict(), Dict(), Dict(), RA.Formula[],
                      RA.truth(logic, true), Dict())
    rates = Dict(i => _var(_rate(checker, i)) for i in 1:d)
    for i in 1:l
        formula = RA.substitute(logic, data.rates[i], rates)
        push!(checker.rates, formula)
        # Without any admissible rate every rate is a mode, and time cannot pass (Mode in Lean)
        nonempty = RA.istrue(RA.exists(logic, _rates(checker), formula))
        push!(checker.nonempty, nonempty)
        push!(checker.mode, nonempty ? formula : RA.truth(logic, true))
    end
    _set_contexts!(checker, Rational{BigInt}(time_limit))
    return checker
end

"The remaining time `b` compared with the rational `q`."
_compare_budget(c::Checker, relation::Symbol, q::Rational) =
    _compare(c, RA.scale(_var(_budget(c)), RA.ExactInt(denominator(q))) - RA.constant(RA.ExactInt(numerator(q))), relation)

"""
The states in which stages are evaluated: the budget is between zero and the time limit, and a
location is only entered with values that every edge to it or the initial valuation allows, e.g.
with a clock of value zero if all of them reset it. `initial_context` describes the start.
"""
function _set_contexts!(c::Checker, time_limit::Rational)
    logic, data = c.logic, c.data
    budget = _and(c, _compare_budget(c, :>=, 0 // 1), _compare_budget(c, :<=, time_limit))
    for i in eachindex(data.invariants)
        entries = RA.Formula[_entry_facts(c, e) for e in eachindex(data.outcomes) if data.target[e] == i]
        i == data.initial && push!(entries, data.initial_valuation)
        push!(c.context, _and(c, budget, _common_facts(c, entries)))
    end
    c.initial_context = _and(c, data.initial_valuation, _compare_budget(c, :(==), time_limit))
end

"The conditions on the values after edge `e` that do not mention the values before it, over `v`."
function _entry_facts(c::Checker, e::Int)::RA.Formula
    d = _d(c)
    relation = c.data.outcomes[e]
    parts = relation.kind == RA.CONJUNCTION ? relation.parts : RA.Formula[relation]
    # A variable that the edge keeps has the same value before and after it
    kept = Dict{Int, RA.Poly}(i => _var(d + i) for i in 1:d if _compare(c, _var(d + i) - _var(i), :(==)) in parts)
    relation = RA.substitute(c.logic, relation, kept)
    parts = relation.kind == RA.CONJUNCTION ? relation.parts : RA.Formula[relation]
    facts = _and(c, filter(f -> !any(i -> RA.mentions(f, i), 1:d), parts)...)
    return RA.substitute(c.logic, facts, Dict{Int, RA.Poly}(d + i => _var(i) for i in 1:d))
end

"The parts of the given conjunctions that hold in all of them."
function _common_facts(c::Checker, entries::Vector{RA.Formula})::RA.Formula
    parts(f) = f.kind == RA.CONJUNCTION ? f.parts : RA.Formula[f]
    implied(f, fact) = fact in parts(f) || fact.kind == RA.ATOM &&
        iszero(RA.known_signs(c.logic, RA.assuming(c.logic, f), fact.polynomial) & ~fact.signs)
    return _and(c, filter(fact -> all(f -> implied(f, fact), entries), unique(reduce(vcat, parts.(entries); init=RA.Formula[])))...)
end

# --------------------------------------------------------------------------- #
# Formulas of a residence
# --------------------------------------------------------------------------- #

_and(c::Checker, parts...) = RA.conjunction(c.logic, RA.Formula[parts...])
_or(c::Checker, parts...) = RA.disjunction(c.logic, RA.Formula[parts...])
_not(c::Checker, f::RA.Formula) = RA.negation(c.logic, f)
_implies(c::Checker, f::RA.Formula, g::RA.Formula) = _or(c, _not(c, f), g)
_compare(c::Checker, p::RA.Poly, relation::Symbol) = RA.compare(c.logic, p, relation)
_true(c::Checker) = RA.truth(c.logic, true)

"The valuation `v + τ r` after delay `τ`, as substitution for the variables `1:d`."
_along(c::Checker, τ::RA.Poly) = Dict{Int, RA.Poly}(i => _var(i) + τ * _var(_rate(c, i)) for i in 1:_d(c))

"A formula over `(v, r, t)` at another delay."
_at_delay(c::Checker, f::RA.Formula, τ::RA.Poly) = RA.substitute(c.logic, f, Dict(_delay(c) => τ))

_compile(c::Checker, constraint::Constraint) = get!(() -> compile(c.logic, constraint, c.data.names), c.compiled, constraint)

"The edge relation over `(v, w)`, with `w` the values after the jump."
function _outcome(c::Checker, e::Int)::RA.Formula
    d = _d(c)
    return RA.substitute(c.logic, c.data.outcomes[e], Dict(d + i => _var(_after(c, i)) for i in 1:d))
end

"`∃w EdgeOutcome`: edge `e` is enabled at valuation `v`."
function _enabled(c::Checker, e::Int)::RA.Formula
    @something(c.enabled[e], begin
        f = RA.exists(c.logic, _afters(c), _outcome(c, e))
        c.enabled[e] = f
    end)
end

"""
Whether the invariant of location `i` holds on a whole segment as soon as it holds at both
ends. This is the case for a conjunction of affine comparisons other than `≠`: along a segment
each of them compares an affine function of the position with zero.
"""
function _convex(c::Checker, i::Int)::Bool
    f = c.data.invariants[i]
    f.kind == RA.CONSTANT && return true
    parts = f.kind == RA.CONJUNCTION ? f.parts : [f]
    return all(a -> a.kind == RA.ATOM && a.signs != RA.NONZERO && _affine(a.polynomial), parts)
end

"`∀s ∈ [0, 1], invariant(v + s Δ)` for the displacement `Δ`, as formula over `v` and `Δ`."
function _on_segment(c::Checker, i::Int, Δ::Dict{Int, RA.Poly})::RA.Formula
    invariant = c.data.invariants[i]
    _convex(c, i) && return _and(c, invariant, RA.substitute(c.logic, invariant,
        Dict{Int, RA.Poly}(j => _var(j) + Δ[j] for j in 1:_d(c))))
    s = _auxiliary(c, 1)
    on = _and(c, _compare(c, _var(s), :>=), _compare(c, _var(s) - RA.constant(1), :<=))
    along = Dict{Int, RA.Poly}(j => _var(j) + _var(s) * Δ[j] for j in 1:_d(c))
    return RA.forall(c.logic, s, _implies(c, on, RA.substitute(c.logic, invariant, along)))
end

"""
The invariant holds on `[0, t]` along the rate `r`, for `t ≥ 0`. For a convex invariant it is
checked at both ends, otherwise at every `s ∈ [0, t]`.
"""
function _flow_invariant(c::Checker, i::Int)::RA.Formula
    t = _var(_delay(c))
    _convex(c, i) && return _on_segment(c, i, Dict{Int, RA.Poly}(j => t * _var(_rate(c, j)) for j in 1:_d(c)))
    s = _auxiliary(c, 1)
    on = _and(c, _compare(c, _var(s), :>=), _compare(c, _var(s) - t, :<=))
    return RA.forall(c.logic, s, _implies(c, on, RA.substitute(c.logic, c.data.invariants[i], _along(c, _var(s)))))
end

"`Flow`: the rate is admissible, the delay `t` is nonnegative and the invariant holds on `[0, t]`."
function _flow(c::Checker, i::Int)::RA.Formula
    @something(c.flow[i], begin
        f = _and(c, c.rates[i], _compare(c, _var(_delay(c)), :>=), _flow_invariant(c, i))
        c.flow[i] = f
    end)
end

"`Dead`: neither time nor an action can progress after delay `t`."
function _dead(c::Checker, i::Int)::RA.Formula
    @something(c.dead[i], begin
        s = _auxiliary(c, 3)
        t = _var(_delay(c))
        later = RA.exists(c.logic, s, _and(c, _compare(c, t - _var(s), :<), _at_delay(c, _flow(c, i), _var(s))))
        enabled = _or(c, [RA.substitute(c.logic, _enabled(c, e), _along(c, t)) for e in c.data.leaving[i]]...)
        f = _and(c, _not(c, later), _not(c, _and(c, _flow(c, i), enabled)))
        c.dead[i] = f
    end)
end

"""
    fixed(c::Checker, i::Int, ψ::State_Formula)::Union{Bool, Nothing}

The truth of `ψ` if it is determined by the location `i` alone (`fixed` in Lean). A constraint
whose formula is constant counts as determined as well.
"""
function fixed(c::Checker, i::Int, ψ::State_Formula)::Union{Bool, Nothing}
    @match ψ begin
        State_Constraint(constraint) => (f = _compile(c, constraint); RA.istrue(f) ? true : RA.isfalse(f) ? false : nothing)
        State_Location(name) => c.data.location_index[name] == i
        State_Deadlock() => nothing
        State_Not(f) => (value = fixed(c, i, f); isnothing(value) ? nothing : !value)
        State_And(left, right) => _fixed_and(fixed(c, i, left), fixed(c, i, right))
        State_Or(left, right) => _fixed_or(fixed(c, i, left), fixed(c, i, right))
        State_Imply(left, right) => _fixed_or(_fixed_not(fixed(c, i, left)), fixed(c, i, right))
    end
end

_fixed_not(a) = isnothing(a) ? nothing : !a
_fixed_and(a, b) = a === false || b === false ? false : a === true && b === true ? true : nothing
_fixed_or(a, b) = a === true || b === true ? true : a === false && b === false ? false : nothing

"`test`: the formula `ψ` at location `i` and the valuation given by `values`."
function _test(c::Checker, ψ::State_Formula, i::Int, values::Dict{Int, RA.Poly}, dead)::RA.Formula
    @match ψ begin
        State_Constraint(constraint) => RA.substitute(c.logic, _compile(c, constraint), values)
        State_Location(name) => RA.truth(c.logic, c.data.location_index[name] == i)
        State_Deadlock() => dead()
        State_Not(f) => _not(c, _test(c, f, i, values, dead))
        State_And(left, right) => _and(c, _test(c, left, i, values, dead), _test(c, right, i, values, dead))
        State_Or(left, right) => _or(c, _test(c, left, i, values, dead), _test(c, right, i, values, dead))
        State_Imply(left, right) => _implies(c, _test(c, left, i, values, dead), _test(c, right, i, values, dead))
    end
end

"`atTime`: `ψ` holds after delay `t`."
function _at(c::Checker, i::Int, ψ::State_Formula)::RA.Formula
    get!(c.at, (i, ψ)) do
        value = fixed(c, i, ψ)
        isnothing(value) || return RA.truth(c.logic, value)
        _test(c, ψ, i, _along(c, _var(_delay(c))), () -> _dead(c, i))
    end
end

"`running`: the stop formula does not hold on `[0, t)` if `strict`, or on `[0, t]`."
function _running(c::Checker, i::Int, strict::Bool)::RA.Formula
    get!(c.running, (i, strict)) do
        fixed(c, i, c.stop) === false && return _true(c)
        s = _auxiliary(c, 2)
        before = _and(c, _compare(c, _var(s), :>=), _compare(c, _var(s) - _var(_delay(c)), strict ? :< : :<=))
        RA.forall(c.logic, s, _implies(c, before, _not(c, _at_delay(c, _at(c, i, c.stop), _var(s)))))
    end
end

"`segment`: `ψ` holds at some (`:eventually`) or every (`:always`) visited instant up to `t`."
function _segment(c::Checker, i::Int, op::Symbol, ψ::State_Formula)::RA.Formula
    get!(c.segment, (i, op, ψ)) do
        value = fixed(c, i, ψ)
        isnothing(value) || return RA.truth(c.logic, value)
        s = _var(_auxiliary(c, 4))
        visit = _or(c, _compare(c, s, :(==)), _and(c, _at_delay(c, _flow(c, i), s),
            _compare(c, s - _var(_delay(c)), :<=), _at_delay(c, _running(c, i, true), s)))
        holds = _at_delay(c, _at(c, i, ψ), s)
        op == :eventually ? RA.exists(c.logic, _auxiliary(c, 4), _and(c, visit, holds)) :
            RA.forall(c.logic, _auxiliary(c, 4), _implies(c, visit, holds))
    end
end

# --------------------------------------------------------------------------- #
# Stages
# --------------------------------------------------------------------------- #

"""
    Step

One stage for a query: `coalition`, `op` and `ψ` of `<<coalition>> op ψ`, the previous stage and
the continuation `post[e]` of each edge, i.e. every outcome of `e` lies in the previous stage.
The stage only has to be correct where `context[i]` holds for location `i`.
"""
struct Step
    checker::Checker
    coalition::Vector{Agent}
    op::Symbol
    ψ::State_Formula
    previous::Vector{RA.Formula}
    context::Vector{RA.Formula}
    post::Vector{Union{Nothing, RA.Formula}}
end

"`∀w (EdgeOutcome e v w → W_m(target e, w, b))`, over `(v, b)`."
function _post(s::Step, e::Int)::RA.Formula
    @something(s.post[e], begin
        c = s.checker
        target = RA.substitute(c.logic, s.previous[c.data.target[e]], Dict(i => _var(_after(c, i)) for i in 1:_d(c)))
        # The edge is taken from a valuation in the source invariant, with a positive budget left
        context = _and(c, c.data.invariants[c.data.source[e]], _compare(c, _var(_budget(c)), :>))
        f = RA.forall(c.logic, _afters(c), _implies(c, _outcome(c, e), target), context)
        s.post[e] = f
    end)
end

"`safe`: after delay `τ`, every outcome of the given edges satisfies the objective."
function _safe(s::Step, i::Int, τ::RA.Poly, edges)::RA.Formula
    c = s.checker
    segment = _at_delay(c, _segment(c, i, s.op, s.ψ), τ)
    shifted = merge(_along(c, τ), Dict(_budget(c) => _var(_budget(c)) - τ))
    parts = map(edges) do e
        post = RA.substitute(c.logic, _post(s, e), shifted)
        if s.op == :eventually
            _or(c, segment, post)
        else
            # ∀w (outcome → segment ∧ W) is (enabled → segment) ∧ ∀w (outcome → W)
            enabled = RA.substitute(c.logic, _enabled(c, e), _along(c, τ))
            _and(c, _implies(c, enabled, segment), post)
        end
    end
    return _and(c, parts...)
end

"`guards`: up to delay `τ`, no opponent edge leads to a state that violates the objective."
function _guards(s::Step, i::Int, τ::RA.Poly)::RA.Formula
    c = s.checker
    opponents = filter(e -> !(c.data.owner[e] in s.coalition), c.data.leaving[i])
    isempty(opponents) && return _true(c)
    u = _var(_other(c))
    when = _and(c, _compare(c, u - τ, :<=), _compare(c, u - _var(_budget(c)), :<),
                _at_delay(c, _flow(c, i), u), _at_delay(c, _running(c, i, false), u))
    return RA.forall(c.logic, _other(c), _implies(c, when, _safe(s, i, u, opponents)))
end

"`move`: the coalition commits to one delay, at which it acts or lets the residence end."
function _move(s::Step, i::Int, last_jump::Bool)::RA.Formula
    c = s.checker
    if last_jump || fixed(c, i, c.stop) === true
        return _at_delay(c, _segment(c, i, s.op, s.ψ), RA.constant(0))
    end
    b = _var(_budget(c))
    finish = _at_delay(c, _segment(c, i, s.op, s.ψ), b)
    menu = unique(c.data.decision[e] for e in c.data.leaving[i] if c.data.owner[e] in s.coalition)
    isempty(menu) && return _and(c, finish, _guards(s, i, b))
    t = _var(_delay(c))
    acts = map(menu) do x
        edges = filter(e -> c.data.decision[e] == x, c.data.leaving[i])
        enabled = _or(c, [RA.substitute(c.logic, _enabled(c, e), _along(c, t)) for e in edges]...)
        _and(c, _compare(c, t - b, :<), _flow(c, i), enabled, _running(c, i, false), _safe(s, i, t, edges))
    end
    choice = _or(c, _and(c, _compare(c, t - b, :(==)), finish), acts...)
    return RA.exists(c.logic, _delay(c), _and(c, choice, _guards(s, i, t)), _and(c, s.context[i], c.mode[i]))
end

"`decided`: the objective is settled on entry, whatever happens next."
function _decided(s::Step, i::Int)::Union{Bool, Nothing}
    value = fixed(s.checker, i, s.ψ)
    s.op == :eventually && value === true && return true
    s.op == :always && value === false && return false
    return nothing
end

"`step`: for every announced rate the coalition has a good joint move."
function _step(s::Step, i::Int, last_jump::Bool)::RA.Formula
    c = s.checker
    decided = _decided(s, i)
    isnothing(decided) || return RA.truth(c.logic, decided)
    move = _move(s, i, last_jump)
    return RA.forall(c.logic, _rates(c), _implies(c, c.mode[i], move), s.context[i])
end

"The locations that can be entered by one more jump from one of the given locations."
_successors(c::Checker, locations)::Vector{Int} =
    sort!(unique(c.data.target[e] for i in locations for e in c.data.leaving[i]))

"All formulas that are used after the current elimination."
function _live_formulas(c::Checker, s::Step, next::Vector{RA.Formula})
    known(formulas) = Iterators.filter(!isnothing, formulas)
    return Iterators.flatten((c.data.invariants, c.data.rates, c.data.outcomes, (c.data.initial_valuation, c.initial_context),
        values(c.compiled), c.rates, c.mode, known(c.flow), known(c.enabled), known(c.dead), values(c.at), values(c.running),
        values(c.segment), values(c.winning), c.context, s.previous, s.context, known(s.post), next))
end

"""
    winning(c::Checker, coalition, op, ψ, depth, max_steps)::RA.Formula

The stage `depth + 1` for the initial location (`stages` in Lean), as formula over `(v, b)` that is
correct for the initial valuations and the time limit. Stage `m` is evaluated with
`max(max_steps - (depth + 1 - m), 0)` remaining jumps. The step only depends on whether this number
is zero, so a stage that repeats the previous one is final. Stage `m` is only computed for the
locations that a play can enter with its `(depth + 1 - m)`-th jump.
"""
function winning(c::Checker, coalition::Vector{Agent}, op::Symbol, ψ::State_Formula, depth::Int,
                 max_steps::Union{Int, Nothing})::RA.Formula
    key = (sort(coalition), op, ψ, depth)
    haskey(c.winning, key) && return c.winning[key]
    initial = c.data.initial
    l = length(c.data.game.locations)
    # The locations after 1, 2, ... jumps, and all of them together for the stages before
    entered = Vector{Int}[]
    for _ in 1:min(l, depth)
        push!(entered, _successors(c, isempty(entered) ? [initial] : entered[end]))
    end
    reachable = sort!(unique(reduce(vcat, entered; init=Int[])))
    stage = fill(RA.truth(c.logic, false), l)
    function step(m, locations, context)
        last_jump = !isnothing(max_steps) && max_steps - (depth + 1 - m) <= 0
        s = Step(c, coalition, op, ψ, stage, context, fill(nothing, length(c.data.game.edges)))
        next = fill(RA.truth(c.logic, false), l)
        for i in locations
            RA.trim!(c.logic, _live_formulas(c, s, next))
            next[i] = RA.minimize(c.logic, _step(s, i, last_jump), context[i])
        end
        c.statistics["stages"] = get(c.statistics, "stages", 0) + 1
        c.statistics["stage_size"] = max(get(c.statistics, "stage_size", 0), sum(RA.formula_size, next))
        return next, last_jump
    end
    for m in 1:depth
        jumps = depth + 1 - m
        next, last_jump = step(m, jumps < l ? entered[jumps] : reachable, c.context)
        repeated = !last_jump && m > 1 && jumps >= l && all(next .=== stage)
        stage = next
        repeated && break
    end
    stage, _ = step(depth + 1, [initial], fill(c.initial_context, l))
    c.winning[key] = stage[initial]
    return stage[initial]
end

# --------------------------------------------------------------------------- #
# Progress
# --------------------------------------------------------------------------- #

"""
    fast_runs(c::Checker, n)::Vector{RA.Formula}

`FastReturn` of `SlowCycles.lean` as formulas over `(v, b)`, for any last location: a run of
exactly `n` moves from location `i` and valuation `v` that takes less than `b`.
"""
function fast_runs(c::Checker, n::Int)::Vector{RA.Formula}
    fast = fill(_compare(c, _var(_budget(c)), :>), length(c.data.game.locations))
    for _ in 1:n
        RA.checkpoint(c.logic)
        RA.poll_deadline()
        fast = _extend(c, fast)
        all(RA.isfalse, fast) && break
    end
    return fast
end

"The locations that lie on a common cycle with location `i`, including `i` if it is on a cycle."
function _cycle_locations(c::Checker, i::Int)::Vector{Int}
    function reachable(adjacency, endpoints)
        found = BitSet()
        open = copy(adjacency[i])
        while !isempty(open)
            RA.checkpoint(c.logic)
            j = endpoints[pop!(open)]
            j in found && continue
            push!(found, j)
            append!(open, adjacency[j])
        end
        return found
    end
    (; source, target, leaving, entering) = c.data
    forward = reachable(leaving, target)
    i in forward || return Int[]
    return collect(intersect!(forward, reachable(entering, source)))
end

"""
`noFastReturnFormula`: no return to any location in at most `l` moves takes less than `b`.

A return that visits its first location in between starts with a shorter return that takes at most
as long. So only runs without such visits are extended, and only through locations on a cycle.
"""
function no_fast_return(c::Checker)::RA.Formula
    l = length(c.data.game.locations)
    never = RA.truth(c.logic, false)
    parts = RA.Formula[]
    values = collect(1:_d(c))
    for target in 1:l
        RA.checkpoint(c.logic)
        cycle = _cycle_locations(c, target)
        isempty(cycle) && continue
        fast = fill(never, l)
        fast[target] = _compare(c, _var(_budget(c)), :>)
        for _ in eachindex(cycle)
            fast = _extend(c, fast, cycle)
            # A run that ends in `target` and starts there
            push!(parts, _not(c, RA.exists(c.logic, values, fast[target])))
            fast[target] = never
            all(RA.isfalse, fast) && break
        end
    end
    return RA.minimize(c.logic, _and(c, parts...))
end

"""
`FastStep`: one more move, with its rate, delay and edge, in front of the runs of `fast`. Only runs
from the locations in `starts` are computed.

The rate `r` and the delay `t` are both existential, so they are replaced by the displacement
`y = t r`, which keeps the formulas linear if the game is: for `t > 0` the rate `y / t` is
admissible iff the homogenized rate constraint holds for `(y, t)`, and for `t = 0` the
valuation stays put. The variables of the rates hold `y`.
"""
function _extend(c::Checker, fast::Vector{RA.Formula}, starts=eachindex(fast))::Vector{RA.Formula}
    l = length(fast)
    d = _d(c)
    b = _var(_budget(c))
    t = _var(_delay(c))
    jumps = map(eachindex(c.data.game.edges)) do e
        c.data.source[e] in starts || return RA.truth(c.logic, false)
        target = RA.substitute(c.logic, fast[c.data.target[e]], Dict(i => _var(_after(c, i)) for i in 1:d))
        RA.exists(c.logic, _afters(c), _and(c, _outcome(c, e), target))
    end
    y = Dict{Int, RA.Poly}(j => _var(_rate(c, j)) for j in 1:d)
    shifted = merge(Dict{Int, RA.Poly}(j => _var(j) + y[j] for j in 1:d), Dict(_budget(c) => b - t))
    return map(1:l) do i
        i in starts && c.nonempty[i] || return RA.truth(c.logic, false)
        leaving = c.data.leaving[i]
        standing = _and(c, c.data.invariants[i], _or(c, [jumps[e] for e in leaving]...))
        edges = _or(c, [RA.substitute(c.logic, jumps[e], shifted) for e in leaving]...)
        rates = RA.homogenize(c.logic, c.rates[i], _rates(c), _delay(c))
        moving = _and(c, _compare(c, t, :>), rates, _on_segment(c, i, y), edges)
        RA.minimize(c.logic, _or(c, standing, RA.exists(c.logic, [_delay(c); _rates(c)], moving)))
    end
end

"`noFastRunFormula`: no run of `moves` moves takes less than `b`."
function no_fast_run(c::Checker, moves::Int)::RA.Formula
    fast = fast_runs(c, moves)
    values = collect(1:_d(c))
    return RA.minimize(c.logic, _and(c, [_not(c, RA.exists(c.logic, values, f)) for f in fast]...))
end
