"""
    state.jl

State formulas of hybrid ATL: locations, constraints, `deadlock` and their Boolean
combinations.

# Types:
- `State_Formula`: Abstract type of all state formulas.
- `State_Location`, `State_Constraint`, `State_Deadlock`: Atomic state formulas.
- `State_And`, `State_Or`, `State_Not`, `State_Imply`: Boolean combinations.

# Functions:
- `get_all_constraints(formula::State_Formula)::Set{Constraint}`: All constraints in a formula.
- `mentions_deadlock(formula::State_Formula)::Bool`: Whether a formula contains `deadlock`.
- `state_to_string(formula::State_Formula)::String`: Pretty-print a formula.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

export State_Formula, State_Location, State_Constraint, State_And, State_Or, State_Not, State_Imply, State_Deadlock
export get_all_constraints, mentions_deadlock, state_to_string

"Abstract type of all state formulas."
abstract type State_Formula <: Logic_Formula end

"The game is in the location `proposition`."
struct State_Location <: State_Formula
    proposition::Symbol
end

"The variables satisfy `constraint`."
struct State_Constraint <: State_Formula
    constraint::Constraint
end

"The conjunction `left && right`."
struct State_And <: State_Formula
    left::State_Formula
    right::State_Formula
end

"The disjunction `left || right`."
struct State_Or <: State_Formula
    left::State_Formula
    right::State_Formula
end

"The negation `!formula`."
struct State_Not <: State_Formula
    formula::State_Formula
end

"The implication `left -> right`."
struct State_Imply <: State_Formula
    left::State_Formula
    right::State_Formula
end

"The play is stuck: time cannot pass and no agent can take an edge."
struct State_Deadlock <: State_Formula
end

"""
    get_all_constraints(formula::State_Formula)::Set{Constraint}

The constraints in a formula.
"""
function get_all_constraints(formula::State_Formula)::Set{Constraint}
    @match formula begin
        State_Location(_) => Set{Constraint}()
        State_Constraint(constraint) => Set([constraint])
        State_And(left, right) => get_all_constraints(left) ∪ get_all_constraints(right)
        State_Or(left, right) => get_all_constraints(left) ∪ get_all_constraints(right)
        State_Not(subformula) => get_all_constraints(subformula)
        State_Imply(left, right) => get_all_constraints(left) ∪ get_all_constraints(right)
        State_Deadlock() => Set{Constraint}()
    end
end

"""
    mentions_deadlock(formula::State_Formula)::Bool

Whether `deadlock` occurs in a formula.
"""
function mentions_deadlock(formula::State_Formula)::Bool
    @match formula begin
        State_Deadlock() => true
        State_Not(subformula) => mentions_deadlock(subformula)
        State_And(left, right) => mentions_deadlock(left) || mentions_deadlock(right)
        State_Or(left, right) => mentions_deadlock(left) || mentions_deadlock(right)
        State_Imply(left, right) => mentions_deadlock(left) || mentions_deadlock(right)
        _ => false
    end
end

"""
    state_to_string(formula::State_Formula)::String

Pretty-print a formula in the syntax that the parser reads.
"""
function state_to_string(formula::State_Formula)::String
    @match formula begin
        State_Location(loc) => String(loc)
        State_Constraint(constraint) => constraint_to_string(constraint)
        State_And(left, right) => "($(state_to_string(left)) && $(state_to_string(right)))"
        State_Or(left, right) => "($(state_to_string(left)) || $(state_to_string(right)))"
        State_Not(subformula) => "!$(state_to_string(subformula))"
        State_Imply(left, right) => "($(state_to_string(left)) -> $(state_to_string(right)))"
        State_Deadlock() => "deadlock"
    end
end
