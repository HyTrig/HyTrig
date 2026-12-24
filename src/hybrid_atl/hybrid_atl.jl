"""
    hybrid_atl.jl

The module of the logic hybrid ATL, in which the queries are written.

# Types:
- `Logic_Formula`: Abstract type of all formulas.
- `Termination_Conditions`: When the plays of a Hybrid Game with Triggers end.
- `PHG_Termination_Conditions`: When the plays of a Polynomial Hybrid Game end.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

module HybridATL

using DataStructures, Match, Reexport

include("../hybrid_games/hybrid_games.jl")
@reexport using .HybridGames
import .HybridGames: round4

export Logic_Formula, Termination_Conditions, PHG_Termination_Conditions

"Abstract type of all formulas."
abstract type Logic_Formula end

include("state.jl")
include("strategy.jl")

"""
    Termination_Conditions(time_limit::Float64, max_steps::Int64, state_formula::State_Formula)

Termination conditions for checking a Hybrid Game with Triggers. A play ends at
`time_limit`, after `max_steps` jumps, or as soon as `state_formula` holds.
"""
struct Termination_Conditions
    time_limit::Float64
    max_steps::Int64
    state_formula::State_Formula
end

"""
    PHG_Termination_Conditions

Termination conditions for checking a PHG, with exact numbers. A play ends at
`time_limit`, after `max_steps` jumps (`nothing` is unlimited), or as soon as
`state_formula` holds.

`min_time` does not end plays. It claims that every cycle takes at least that
long or, if `moves` is given, that every `moves` consecutive jumps do. The checker
verifies the claim and uses it to bound the number of jumps. Without a claim
and without `max_steps` it searches for a minimum cycle time.
"""
struct PHG_Termination_Conditions
    time_limit::Rational{BigInt}
    max_steps::Union{Int64, Nothing}
    state_formula::State_Formula
    min_time::Union{Rational{BigInt}, Nothing}
    moves::Union{Int64, Nothing}

    function PHG_Termination_Conditions(time_limit, max_steps=nothing,
                                        state_formula=State_Constraint(Truth(false)),
                                        min_time=nothing, moves=nothing)
        time_limit >= 0 || throw(ArgumentError("the time bound must not be negative"))
        isnothing(max_steps) || max_steps >= 0 || throw(ArgumentError("max_steps must not be negative"))
        isnothing(min_time) || min_time > 0 || throw(ArgumentError("min_time must be positive"))
        isnothing(moves) || moves > 0 || throw(ArgumentError("moves must be positive"))
        isnothing(moves) || !isnothing(min_time) || throw(ArgumentError("moves requires min_time"))
        new(time_limit, max_steps, state_formula, min_time, moves)
    end
end

end
