"""
    HGT GUI

This file contains all definitions related to Hybrid Games with Triggers in the GUI of HyTrig.

# Types:
- `HGT_Result`: A verified query.

# Global variables:
- `hgt_models::JuliaPropertyMap`: A map to store item models of HGT objects.
- `hgt_tree::Vector{Union{GUINode, Nothing}}`: The displayed nodes of the game trees.
- `hgt_results::Vector{HGT_Result}`: The results of the last verification.
- `current_query::Int`: The index of the query whose tree is displayed.

# Authors:
- 
"""

"""
    hgt_models::JuliaPropertyMap

A map to store item models of HGT objects.
"""
hgt_models::JuliaPropertyMap = JuliaPropertyMap()


include("hgt_tree.jl")
include("hgt_objects.jl")

"""
    hgt_tree::Vector{Union{GUINode, Nothing}}

The displayed node of the game tree of every query, or `nothing` before it is opened or if inconclusive.
Empty unless the current game was verified.
"""
hgt_tree::Vector{Union{GUINode, Nothing}} = []

"""
    HGT_Result(formula::String, answer::String, tree::Union{RootNode, Nothing})

A verified query with its answer, `"true"`, `"false"` or the reason why it is inconclusive, and
its game tree.
"""
struct HGT_Result
    formula::String
    answer::String
    tree::Union{RootNode, Nothing}
end

"""
    hgt_results::Vector{HGT_Result}

The results of the last verification, in the same order as `hgt_tree`.
"""
hgt_results::Vector{HGT_Result} = []

"""
    current_query::Int

The index of the query whose tree is displayed, or `-1`.
"""
current_query::Int = -1

include("hgt_functions.jl")
