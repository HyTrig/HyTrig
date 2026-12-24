"""
    transitions.jl

The jumps of a Hybrid Game with Triggers.

# Functions:
- `discrete_transition(start_config, edge)::Configuration`: Take an edge.
- `enabled(edge, valuation)::Bool`: Whether an edge can be taken.
- `select_edges(config, decision)::Vector{HGT_Edge}`: The edges that a decision can take.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

"""
    discrete_transition(start_config::Configuration, edge::Edge)::Configuration

The configuration after taking `edge`. A jump takes no time.
"""
function discrete_transition(start_config::Configuration, edge::Edge)::Configuration
    Configuration(edge.target_location, 
                  discrete_evolution(start_config.valuation, edge.jump),
                  start_config.global_clock
                 )
end

# Evaluate a jump once and keep the checked valuation for the search tree.
function _successor(config::Configuration, edge::HGT_Edge)
    evaluate(edge.guard, config.valuation) || return nothing
    candidate = discrete_transition(config, edge)
    return evaluate(candidate.location.invariant, candidate.valuation) ? candidate : nothing
end

"""
    enabled(edge::HGT_Edge, valuation::Valuation)::Bool

Whether `edge` can be taken: its guard holds, and the values after the jump satisfy the
invariant of the target location.
"""
function enabled(edge::HGT_Edge, valuation::Valuation)::Bool
    return !isnothing(_successor(Configuration(edge.start_location, valuation, 0.0), edge))
end

"""
    select_edges(config, decision::Decision)::Vector{HGT_Edge}

The enabled edges that `decision` can take in `config`.
"""
function select_edges(config, decision::Decision)::Vector{HGT_Edge}
    selected_edges = HGT_Edge[]
    for edge in config.location.edges
        if edge.decision == decision && enabled(edge, config.valuation) 
            push!(selected_edges, edge)
        end
    end
    return selected_edges
end
