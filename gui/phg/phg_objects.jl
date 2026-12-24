"""
    PHG Objects

This file defines the QML objects used in the HyTrig GUI by the PHG game type.
All numbers are kept as strings, so that no constant is rounded.

# Types:
- `QPHGAgent`, `QPHGAction`: An agent or action with its name.
- `QPHGVariable`: A variable with the constraint on its initial value.
- `QPHGLocation`: A location with invariant and flow.
- `QPHGEdge`: An edge with guard, decision and jump.
- `QPHGQuery`: A query and its last verification result.

# Global variables:
- `phg_agent_list`, `phg_action_list`, `phg_variable_list`, `phg_location_list`,
  `phg_edge_list`, `phg_query_list`: The elements of the current game.

# Authors:
-
"""

mutable struct QPHGAgent
    name::String
end

QPHGAgent() = QPHGAgent("")

mutable struct QPHGAction
    name::String
end

QPHGAction() = QPHGAction("")

mutable struct QPHGVariable
    name::String
    constraint::String
end

QPHGVariable() = QPHGVariable("", "")

mutable struct QPHGLocation
    name::String
    initial::Bool
    invariant::String
    flow::String
end

QPHGLocation() = QPHGLocation("", false, "", "")

mutable struct QPHGEdge
    source::String
    target::String
    guard::String
    agent::String
    action::String
    jump::String
end

QPHGEdge() = QPHGEdge("", "", "", "", "", "")

"""
    QPHGQuery

A query and the result of its last verification: `""`, `"true"`, `"false"` or
the reason for an inconclusive answer.
"""
mutable struct QPHGQuery
    formula::String
    result::String
end

QPHGQuery() = QPHGQuery("", "")

const PHG_CONDITIONS = ("time_bound", "max_steps", "state_formula", "min_time", "moves")

for key in (PHG_CONDITIONS..., "description")
    phg_models[key] = ""
end

phg_agent_list::Vector{QPHGAgent} = QPHGAgent[]
phg_models["agents"] = JuliaItemModel(phg_agent_list)

phg_action_list::Vector{QPHGAction} = QPHGAction[]
phg_models["actions"] = JuliaItemModel(phg_action_list)

phg_variable_list::Vector{QPHGVariable} = QPHGVariable[]
phg_models["variables"] = JuliaItemModel(phg_variable_list)

phg_location_list::Vector{QPHGLocation} = QPHGLocation[]
phg_models["locations"] = JuliaItemModel(phg_location_list)

phg_edge_list::Vector{QPHGEdge} = QPHGEdge[]
phg_models["edges"] = JuliaItemModel(phg_edge_list)

phg_query_list::Vector{QPHGQuery} = QPHGQuery[]
phg_models["queries"] = JuliaItemModel(phg_query_list)

# Role index for writing results from QML
phg_models["role_result"] = roleindex(phg_models["queries"], "result")
