"""
    strategy.jl

Strategy formulas (queries) of hybrid ATL: `<<A>> F φ`, `<<A>> G φ`, `[[A]] F φ`,
`[[A]] G φ` and plain state formulas.

# Types:
- `Strategy_Formula`: Abstract type of all strategy formulas.
- `Strategy_to_State`: A state formula used as a strategy formula.
- `Exist_Always`, `Exist_Eventually`, `All_Always`, `All_Eventually`: The quantified formulas.

# Functions:
- `get_all_constraints(formula::Strategy_Formula)::Set{Constraint}`: All constraints in a formula.
- `strategy_to_string(formula::Strategy_Formula)::String`: Pretty-print a formula.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

export Strategy_Formula, Strategy_to_State, Exist_Always, Exist_Eventually, All_Always, All_Eventually
export get_all_constraints, strategy_to_string

"Abstract type of all strategy formulas."
abstract type Strategy_Formula <: Logic_Formula end

"A state formula as a query. It is evaluated in the initial configuration."
struct Strategy_to_State <: Strategy_Formula
    formula::State_Formula
end

# Formulas are equal if their contents are.
Base.:(==)(x::Strategy_to_State, y::Strategy_to_State) = (
    x.formula == y.formula
)

"`<<agents>> G formula`: the agents can enforce that the formula holds at all times."
struct Exist_Always <: Strategy_Formula
    agents::Vector{Agent}
    formula::State_Formula
end

Base.:(==)(x::Exist_Always, y::Exist_Always) = (
    x.agents == y.agents &&
    x.formula == y.formula
)

"`<<agents>> F formula`: the agents can enforce that the formula holds at some time."
struct Exist_Eventually <: Strategy_Formula
    agents::Vector{Agent}
    formula::State_Formula
end

Base.:(==)(x::Exist_Eventually, y::Exist_Eventually) = (
    x.agents == y.agents &&
    x.formula == y.formula
)

"`[[agents]] G formula`: the agents cannot prevent that the formula holds at all times."
struct All_Always <: Strategy_Formula
    agents::Vector{Agent}
    formula::State_Formula
end

Base.:(==)(x::All_Always, y::All_Always) = (
    x.agents == y.agents &&
    x.formula == y.formula
)

"`[[agents]] F formula`: the agents cannot prevent that the formula holds at some time."
struct All_Eventually <: Strategy_Formula
    agents::Vector{Agent}
    formula::State_Formula
end

Base.:(==)(x::All_Eventually, y::All_Eventually) = (
    x.agents == y.agents &&
    x.formula == y.formula
)

"""
    get_all_constraints(formula::Strategy_Formula)::Set{Constraint}
    get_all_constraints(formulae::Vector{Logic_Formula})::Set{Constraint}

The constraints in one or several formulas.
"""
function get_all_constraints(formula::Strategy_Formula)::Set{Constraint}
    @match formula begin
        Strategy_to_State(f) => get_all_constraints(f)
        Exist_Always(_, f) => get_all_constraints(f)
        Exist_Eventually(_, f) => get_all_constraints(f)
        All_Always(_, f) => get_all_constraints(f)
        All_Eventually(_, f) => get_all_constraints(f)
    end
end

function get_all_constraints(formulae::Vector{Logic_Formula})::Set{Constraint}
    return reduce(union, Set([get_all_constraints(formula) for formula in formulae]), init=Set{Constraint}())
end

"""
    strategy_to_string(formula::Strategy_Formula)::String

Pretty-print a formula in the syntax that the parser reads.
"""
function strategy_to_string(formula::Strategy_Formula)::String
    @match formula begin
        Strategy_to_State(f) => state_to_string(f)
        Exist_Always(a, f) => "<<$(join(a, ", "))>> G $(state_to_string(f))"
        Exist_Eventually(a, f) => "<<$(join(a, ", "))>> F $(state_to_string(f))"
        All_Always(a, f) => "[[$(join(a, ", "))]] G $(state_to_string(f))"
        All_Eventually(a, f) => "[[$(join(a, ", "))]] F $(state_to_string(f))"
    end
end
