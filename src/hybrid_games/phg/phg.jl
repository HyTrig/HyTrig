"""
    phg.jl

Polynomial Hybrid Games. The types mirror those of HGT. Every part of a location
or an edge is a polynomial `Constraint` with exact rational constants.

# Types:
- `PHG_Location`: A location with an invariant and a flow.
- `PHG_Edge`: An edge with a guard and a jump, labelled by an agent and an action.
- `PHG_Game`: The tuple (locations, initial location, initial valuation, agents, actions, edges).

# Constants:
- `Initial_Valuation`: Type of the initial valuation, one constraint per variable.

# Functions:
- `primed(variable::Variable)::Variable`: Name of the value of a variable after a jump.

# Authors:
-
"""

export PHG_Location, PHG_Edge, PHG_Game, Initial_Valuation, primed

"One polynomial constraint per variable. All constraints hold initially."
const Initial_Valuation = OrderedDict{Variable, Constraint}

"""
    primed(variable::Variable)::Variable

The name of `variable` after a jump, e.g. `x'` for `x`.
"""
primed(variable::Variable)::Variable = Symbol(variable, "'")

"""
    PHG_Location(name::Symbol, invariant::Constraint, flow::Constraint)

In `flow`, every variable denotes its rate. The environment picks one rate vector
that satisfies `flow` on entry, and it stays constant until the next jump.
"""
struct PHG_Location <: Location
    name::Symbol
    invariant::Constraint
    flow::Constraint
    edges::Vector

    PHG_Location(name::Symbol, invariant::Constraint, flow::Constraint) = new(name, invariant, flow, [])
end

"""
    PHG_Edge(name, start_location, target_location, guard, decision, jump)

`jump` relates the values `x` before and `x'` after the jump. A variable whose
primed name does not occur in `jump` keeps its value.
"""
struct PHG_Edge <: Edge
    name::Symbol
    start_location::PHG_Location
    target_location::PHG_Location
    guard::Constraint
    decision::Decision
    jump::Constraint
end

"""
    PHG_Game(locations, initial_location, initial_valuation, agents, actions, edges)

A polynomial hybrid game. An agent may take any of its enabled edges at any time,
so there are no triggers. The termination conditions are passed to the model checker.
"""
struct PHG_Game <: Game
    locations::Vector{PHG_Location}
    initial_location::PHG_Location
    initial_valuation::Initial_Valuation
    agents::Vector{Agent}
    actions::Vector{Action}
    edges::Vector{PHG_Edge}

    function PHG_Game(locations::Vector{PHG_Location},
                      initial_location::PHG_Location,
                      initial_valuation::Initial_Valuation,
                      agents::Vector{Agent},
                      actions::Vector{Action},
                      edges::Vector{PHG_Edge})::PHG_Game
        # Adjacency belongs to this game, even if another game supplied the locations.
        owned = [PHG_Location(l.name, l.invariant, l.flow) for l in locations]
        by_name = Dict(l.name => l for l in owned)
        arcs = PHG_Edge[]
        for e in edges
            source, target = by_name[e.start_location.name], by_name[e.target_location.name]
            arc = PHG_Edge(e.name, source, target, e.guard, e.decision, e.jump)
            push!(source.edges, arc)
            push!(arcs, arc)
        end
        new(owned, by_name[initial_location.name], initial_valuation, agents, actions, arcs)
    end
end
