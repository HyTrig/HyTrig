"""
    phg_checker.jl

Model checking for Polynomial Hybrid Games. As for HGT, `check_query` receives the game,
the termination conditions and the query separately. The algorithm is the one of
`Games/PHG/Check.lean` in the Lean package `TimeBoundedGames`, where it is proved correct.
It runs entirely in Julia: the real arithmetic is decided exactly by `RealArithmetic`.

# Types:
- `PHG_Failure`: The reason why a query has no answer.

# Functions:
- `check_query(game, termination_conditions, query)`: Check one query.
- `check_queries(game, termination_conditions, queries)`: Check several queries of one game.
- `jump_bound(game, termination_conditions)`: The number of jumps that the backward induction unfolds.

# Authors:
-
"""

export check_query, check_queries, jump_bound, PHG_Failure

include("compile.jl")
include("stages.jl")

"""
    PHG_Failure(status::Symbol, detail::String)

An inconclusive answer. `status` is `:unsupported` (no bound on the number of jumps exists or
is known), `:invalid_min_time` (the claimed minimum time is wrong), `:timeout`, `:too_complex`
(the real arithmetic exceeds what this implementation supports) or `:error`.
It never means that a query is false.
"""
struct PHG_Failure
    status::Symbol
    detail::String
end

Base.show(io::IO, failure::PHG_Failure) = print(io, failure.status, ": ", failure.detail)

const PHG_Answer = Union{Bool, PHG_Failure}

"""
    Bound

The number of jumps to unfold, how it was obtained and the minimum time `epsilon` that bounds
all cycles or runs of `moves` jumps, if one was used.
"""
struct Bound
    depth::Int
    source::String
    epsilon::Union{Rational{BigInt}, Nothing}
end

# The induction also uses depth + 1. Narrow only after applying the step cap.
function _depth(n::Integer)
    0 <= n < typemax(Int) || throw(RA.Exhausted("the number of jumps exceeds the supported depth"))
    return Int(n)
end

function _horizon(moves::Int, time_limit, epsilon, max_steps=nothing)
    periods = fld(Rational{BigInt}(time_limit), Rational{BigInt}(epsilon))
    budget = BigInt(moves) * (periods + 1)
    return _depth(isnothing(max_steps) ? budget : min(budget, max_steps))
end

"The value of a formula in the remaining time `b` alone at `b = value`."
function _holds_at(c::Checker, f::RA.Formula, value::Rational)::Bool
    result = RA.specialize(c.logic, f, Dict(_budget(c) => RA.Rat(RA.ExactInt(numerator(value)), RA.ExactInt(denominator(value)))))
    return RA.istrue(result)
end

"""
    jump_bound(c::Checker, conditions)::Union{Bound, PHG_Failure}

The depth of `M.depth` in Lean. A claimed minimum time is verified first (`progress`). Without
a claim and without `max_steps`, the exact set of minimum cycle times is computed and the
largest rational one that is convenient is used (it is verified like a claim).
"""
function jump_bound(c::Checker, conditions::PHG_Termination_Conditions)::Union{Bound, PHG_Failure}
    (; time_limit, max_steps, min_time, moves) = conditions
    l = length(c.data.game.locations)
    if !isnothing(min_time)
        valid = isnothing(moves) ? _holds_at(c, no_fast_return(c), min_time) : _holds_at(c, no_fast_run(c, moves), min_time)
        valid || return PHG_Failure(:invalid_min_time, isnothing(moves) ?
            "a cycle takes less than $min_time" : "a run of $moves jumps takes less than $min_time")
        budget = _horizon(something(moves, l), time_limit, min_time, max_steps)
        return Bound(budget, isnothing(moves) ? "min_time" : "min_time with moves", min_time)
    end
    # A step limit needs no progress condition
    isnothing(max_steps) || return Bound(_depth(max_steps), "max_steps", nothing)
    slow = no_fast_return(c)
    b = _budget(c)
    positive = RA.compare(c.logic, _var(b), :>)
    RA.satisfiable_line(c.logic, _and(c, slow, positive), b) ||
        return PHG_Failure(:unsupported, "cycles can be arbitrarily fast, set max_steps or min_time with moves")
    epsilon = _cycle_time(c, slow, time_limit)
    _holds_at(c, slow, epsilon) || return PHG_Failure(:error, "the computed minimum cycle time $epsilon is wrong")
    return Bound(_horizon(l, time_limit, epsilon), "minimum cycle time $epsilon", epsilon)
end

"""
A positive rational minimum cycle time for the set `slow` of all of them, which is closed
downwards. It is chosen as large as needed to make `floor(time_limit / ε)` minimal.
"""
function _cycle_time(c::Checker, slow::RA.Formula, time_limit::Rational{BigInt})::Rational{BigInt}
    b = _budget(c)
    fast = _and(c, _not(c, slow), RA.compare(c.logic, _var(b), :>))
    threshold = RA.positive_threshold(c.logic, fast, b)
    convert(q) = Rational{BigInt}(BigInt(numerator(q)), BigInt(denominator(q)))
    # Every positive time bounds all cycles, e.g. if there are none
    iszero(threshold) && return time_limit + 1
    refine = RA.bound_interval(c.logic, fast, b)
    low, high = refine(0)
    for n in 1:64
        (iszero(time_limit) || fld(time_limit, convert(low)) == fld(time_limit, convert(high))) && break
        low, high = refine(n)
    end
    return convert(max(low, threshold))
end

"`Satisfies` at the initial location as formula over the valuation `v`."
function _at_entry(c::Checker, query::Strategy_Formula, bound::Bound, conditions::PHG_Termination_Conditions)::RA.Formula
    agents = c.data.game.agents
    T = conditions.time_limit
    at_deadline(f) = RA.specialize(c.logic, f, Dict(_budget(c) => RA.Rat(RA.ExactInt(numerator(T)), RA.ExactInt(denominator(T)))))
    enforce(coalition, op, ψ) = at_deadline(winning(c, coalition, op, ψ, bound.depth, conditions.max_steps))
    universal(coalition, op, ψ) = _not(c, enforce(setdiff(agents, coalition), op == :eventually ? :always : :eventually, State_Not(ψ)))
    @match query begin
        Strategy_to_State(ψ) => _test(c, ψ, c.data.initial, Dict{Int, RA.Poly}(), () -> _initially_dead(c))
        Exist_Eventually(coalition, ψ) => enforce(coalition, :eventually, ψ)
        Exist_Always(coalition, ψ) => enforce(coalition, :always, ψ)
        All_Eventually(coalition, ψ) => universal(coalition, :eventually, ψ)
        All_Always(coalition, ψ) => universal(coalition, :always, ψ)
    end
end

"`InitiallyDead`: before a rate is announced, deadlock means blocking under every rate."
function _initially_dead(c::Checker)::RA.Formula
    i = c.data.initial
    dead = _at_delay(c, _dead(c, i), RA.constant(0))
    return RA.forall(c.logic, _rates(c), _implies(c, c.mode[i], dead))
end

"`sentence`: the query holds for every initial valuation."
function _decide(c::Checker, query::Strategy_Formula, bound::Bound, conditions::PHG_Termination_Conditions)::Bool
    entry = _at_entry(c, query, bound, conditions)
    sentence = RA.forall(c.logic, collect(1:_d(c)), _implies(c, c.data.initial_valuation, entry))
    RA.istrue(sentence) || RA.isfalse(sentence) || error("the decision did not eliminate all variables")
    return RA.istrue(sentence)
end

function _failure(e)::PHG_Failure
    e isa InterruptException && throw(e)
    e isa RA.Interrupted && return PHG_Failure(:timeout, "no result within the time limit")
    e isa RA.Exhausted && return PHG_Failure(:too_complex, e.reason)
    e isa StackOverflowError && return PHG_Failure(:too_complex, "the formulas are nested too deeply")
    return PHG_Failure(:error, sprint(showerror, e))
end

"""Compute the jump bound without running queries, using the same failure statuses as check_queries."""
function jump_bound(game::PHG_Game, conditions::PHG_Termination_Conditions; timeout::Real=120)
    timeout > 0 || throw(ArgumentError("the timeout must be positive"))
    try
        checker = Checker(game, conditions.state_formula, conditions.time_limit; seconds=timeout)
        RA.poll_deadline()
        return jump_bound(checker, conditions)
    catch e
        return _failure(e)
    end
end

"""
    check_queries(game::PHG_Game, termination_conditions, queries; timeout=120)

Check several queries of one game. The bound on the number of jumps and all formulas that do
not depend on a query are computed once. `timeout` limits the whole check in seconds. Returns
the answers (`true`, `false` or a `PHG_Failure`), a report and the evaluation time.
"""
function check_queries(game::PHG_Game, termination_conditions::PHG_Termination_Conditions, queries;
                       timeout::Real=120)
    result = _check_queries(game, termination_conditions, queries; timeout)
    return result.answers, result.report, result.elapsed
end

# The benchmark needs structured measurements even if the bound fails.
function _check_queries(game, termination_conditions, queries; timeout)
    timeout > 0 || throw(ArgumentError("the timeout must be positive"))
    start = time()
    query_seconds = Float64[]
    report = IOBuffer()
    answers = PHG_Answer[]
    checker = nothing
    bound = try
        checker = Checker(game, termination_conditions.state_formula, termination_conditions.time_limit; seconds=timeout)
        RA.poll_deadline()
        jump_bound(checker, termination_conditions)
    catch e
        _failure(e)
    end
    bound_seconds = time() - start
    if bound isa PHG_Failure
        println(report, "bound ", bound)
        append!(answers, fill(bound, length(queries)))
    else
        println(report, "depth ", bound.depth, " from ", bound.source, " in ", round(bound_seconds; digits=3), " s")
        for (n, query) in enumerate(queries)
            query_start = time()
            answer = try
                _decide(checker, query, bound, termination_conditions)
            catch e
                _failure(e)
            end
            push!(answers, answer)
            push!(query_seconds, time() - query_start)
            println(report, "query ", n, " ", answer, " in ", round(last(query_seconds); digits=3), " s")
        end
        println(report, "stages ", get(checker.statistics, "stages", 0),
                ", largest stage ", get(checker.statistics, "stage_size", 0), " formula nodes")
    end
    largest_stage = isnothing(checker) ? 0 : get(checker.statistics, "stage_size", 0)
    return (; answers, report=String(take!(report)), elapsed=round4(time() - start),
            bound, bound_seconds, query_seconds, largest_stage)
end

"""
    check_query(game::PHG_Game, termination_conditions, query; timeout=120)

Check one query. Returns the answer (`true`, `false` or a `PHG_Failure`), a report and the
evaluation time.
"""
function check_query(game::PHG_Game, termination_conditions::PHG_Termination_Conditions, query::Strategy_Formula; kwargs...)
    answers, report, evaluation_time = check_queries(game, termination_conditions, [query]; kwargs...)
    return only(answers), report, evaluation_time
end
