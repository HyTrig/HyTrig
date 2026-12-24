"""
    hgt.jl

Hybrid Games with Triggers (HGT).

# Types:
- `HGT_Location`: A location.
- `HGT_Edge`: An edge.
- `HGT_Game`: A game.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

export HGT_Location, HGT_Edge, HGT_Game

"""
    HGT_Location(name::Symbol, invariant::Constraint, flow::Assignment)

A location. The game may stay in it as long as `invariant` holds, and the variables
change with the derivatives in `flow`. Variables that `flow` does not mention are
constant; derivatives that are zero are dropped. `edges` are the edges that leave the
location, they are entered by [`HGT_Game`](@ref).
"""
struct HGT_Location <: Location
    name::Symbol
    invariant::Constraint
    flow::Assignment
    edges::Vector

    function HGT_Location(name::Symbol,
                    invariant::Constraint,
                    flow::Assignment)
        filtered_flow::Assignment = OrderedDict()
        for (var, val) in flow
            if val != Const(0.0)
                filtered_flow[var] = val
            end
        end
        new(name, invariant, filtered_flow, [])
    end
end

"""
    HGT_Edge(name, start_location, target_location, guard, decision, jump)

An edge. It can be taken if `guard` holds and the agent of `decision` takes the action
of `decision`. The assignments of `jump` are carried out one after the other, so that a
later one sees the new values of the earlier ones. Assignments of a variable to itself
are dropped.
"""
struct HGT_Edge <: Edge
    name::Symbol
    start_location::HGT_Location
    target_location::HGT_Location
    guard::Constraint
    decision::Decision
    jump::Assignment

    function HGT_Edge(name::Symbol,
                  start_location::HGT_Location,
                  target_location::HGT_Location,
                  guard::Constraint,
                  decision::Decision,
                  jump::Assignment)
        filtered_jump::Assignment = OrderedDict()
        for (var, val) in jump
            if val != Var(var)
                filtered_jump[var] = val
            end
        end
        new(name, start_location, target_location, guard, decision, filtered_jump)
    end
end

"""
    HGT_Game(locations, initial_location, initial_valuation, agents, actions, edges, triggers)

A Hybrid Game with Triggers. `triggers` has the triggers of every agent: constraints on
which the agent may react when they become true. The constructor enters the edges into
their start locations.
"""
struct HGT_Game <: Game
    locations::Vector{HGT_Location}
    initial_location::HGT_Location
    initial_valuation::Valuation
    agents:: Vector{Agent}
    actions::Vector{Action}
    edges:: Vector{HGT_Edge}
    triggers:: Dict{Agent, Vector{Constraint}}

    function HGT_Game(locations::Vector{HGT_Location}, 
                    initial_location::HGT_Location, 
                    initial_valuation::Valuation, 
                    agents::Vector{Agent}, 
                    actions::Vector{Action},
                    edges::Vector{HGT_Edge},
                    triggers:: Dict{Agent, Vector{Constraint}})::HGT_Game

        # Adjacency belongs to this game, even if another game supplied the locations.
        owned = [HGT_Location(l.name, l.invariant, l.flow) for l in locations]
        by_name = Dict(l.name => l for l in owned)
        arcs = HGT_Edge[]
        for e in edges
            source, target = by_name[e.start_location.name], by_name[e.target_location.name]
            arc = HGT_Edge(e.name, source, target, e.guard, e.decision, e.jump)
            push!(source.edges, arc)
            push!(arcs, arc)
        end
        new(owned, by_name[initial_location.name], initial_valuation, agents, actions, arcs, triggers)
    end
end

include("configuration.jl")
