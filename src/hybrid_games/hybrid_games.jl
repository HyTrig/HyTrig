"""
    hybrid_games.jl

The module of hybrid games: expressions, constraints and the two kinds of games, Hybrid
Games with Triggers (HGT) and Polynomial Hybrid Games (PHG).

# Types:
- `Location`, `Edge`, `Game`, `State`: Abstract types that the HGT types implement.

# Constants:
- `Agent`, `Action`: Types of agent and action names.
- `Decision`: Type of an agent together with the action that it takes.
- `Assignment`: Type of maps from variables to expressions, used by flows and jumps.
- `Valuation`: Type of maps from variables to their values.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

module HybridGames

using DataStructures, DifferentialEquations, Match, FunctionWrappers
using FunctionWrappers: FunctionWrapper

export Agent, Action, Assignment, Valuation, Decision
export Location, Edge, Game, State

include("expression.jl")
include("constraint.jl")

"The name of an agent."
const Agent = Symbol
"The name of an action."
const Action = Symbol
"Expressions for some variables: the derivatives of a flow or the new values of a jump."
const Assignment = OrderedDict{Variable, ExprLike}
"The values of all variables."
const Valuation = OrderedDict{Variable, Float64}
"An agent and the action that it takes."
const Decision = Pair{Agent, Action}

include("evaluation.jl")

"Abstract type of the locations of a game."
abstract type Location end
"Abstract type of the edges of a game."
abstract type Edge end
"Abstract type of all games."
abstract type Game end
"Abstract type of the states of a game."
abstract type State end

include("helper_functions.jl")
include("hgt/hgt.jl")
include("phg/phg.jl")

end
