"""
    node.jl

The game tree that is built while a query is checked. It shows the plays that decide the
query.

# Types:
- `Node`: Abstract type of all nodes.
- `RootNode`: The start of the play.
- `TriggerNode`: A trigger of an agent became true.
- `DecisionNode`: An agent took an action.
- `PropertyNode`: The formula of the query decides the play.
- `FinalNode`: The end of a play.

# Functions:
- `print_tree(root::Node, level=0)::String`: Describe a tree.
- `print_tree(root::Node, query_text::String, result::Bool)::String`: Describe the tree of a query.
- `print_trees(trees, queries_text, results)::String`: Describe the trees of several queries.
- `count_nodes(root::Node)::Int`: The number of nodes of a tree.
- `depth_of_tree(root::Node)::Int`: The number of nodes on the longest path.
- `max_time(root::Node)::Float64`: The latest time at which a path ends.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

export Node, RootNode, TriggerNode, PropertyNode, DecisionNode, FinalNode
export print_trees, print_tree, count_nodes, depth_of_tree, max_time

"Abstract type of the nodes of a game tree."
abstract type Node end

"""
The start of the play. No decisions have been taken yet.
"""
struct RootNode <: Node
    config::Configuration
    level::Int64
    last_taken::Dict{Decision, Float64}
    children::Vector{Node}
end

"""
The configuration after the agent in `reaching_decision` took the action in it. `level`
is the number of jumps so far. `last_taken` records the latest time of each decision on this path.
"""
struct DecisionNode <: Node
    parent::Node
    reaching_decision::Pair{Agent, Action}
    config::Configuration
    level::Int64
    last_taken::Dict{Decision, Float64}
    children::Vector{Node}
end

# Older callers constructed display trees using a set of simultaneous decisions.
RootNode(config, level, taken::Set{Decision}, children) =
    RootNode(config, level, Dict{Decision, Float64}(d => config.global_clock for d in taken), children)
DecisionNode(parent, decision, config, level, taken::Set{Decision}, children) =
    DecisionNode(parent, decision, config, level, Dict{Decision, Float64}(d => config.global_clock for d in taken), children)

"""
The configuration in which the formula of the query decided the play.
"""
struct PropertyNode <: Node
    parent::Node
    config::Configuration
    level::Int64
end

"""
The configuration in which the trigger in `reaching_trigger` became true for its agent.
"""
struct TriggerNode <: Node
    parent::Node
    reaching_trigger::Pair{Agent, Constraint}
    config::Configuration
    level::Int64
    children::Vector{Node}
end

"""
The end of a play. `deadlock` tells whether the play is stuck there.
"""
struct FinalNode <: Node
    parent::Node
    config::Configuration
    level::Int64
    deadlock::Bool
end

# The line that introduces a node.
function _title(node::Node, level)::String
    place = node.config.location.name
    time = "Time: $(round4(node.config.global_clock))"
    @match node begin
        RootNode(_, _, _, children) => "0- RootNode  $place - # Children: $(length(children))"
        DecisionNode(_, decision, _, _, _, children) =>
            "$level- DecisionNode $place - $time - Agent: $(decision.first) - Action: $(decision.second) - # Children: $(length(children))"
        TriggerNode(_, trigger, _, _, children) =>
            "$level- TriggerNode $place - $time - Agent: $(trigger.first) - Trigger: $(constraint_to_string(trigger.second)) - # Children: $(length(children))"
        PropertyNode(_, _, _) => "$level- PropertyNode - $place - $time"
        FinalNode(_, _, _, deadlock) => "$level- $(deadlock ? "Deadlock" : "TerminalNode") - $place - $time"
    end
end

function _print_node(io::IO, node::Node, level)
    indent = node isa RootNode ? "" : "\t"^level
    print(io, indent, _title(node, level), "\n", indent, "Valuation: ", valuation_to_string(node.config.valuation))
end

_children(node::Union{RootNode, DecisionNode, TriggerNode}) = node.children
_children(::Union{PropertyNode, FinalNode}) = ()

function _print_tree(io::IO, root::Node, level)
    _print_node(io, root, level)
    print(io, "\n\n")
    for child in _children(root)
        _print_tree(io, child, level + 1)
    end
end

"""
    print_tree(root::Node, level=0)::String
    print_tree(root::Node, query_text::String, result::Bool)::String

Describe a tree, one node after the other, indented by their depth. The second form
starts with the query and its answer; the root and its children have the same indentation.
"""
print_tree(root::Node, level=0)::String = sprint(_print_tree, root, level)

function print_tree(root::Node, query_text::String, result::Bool)::String
    return sprint() do io
        print(io, query_text, ": ", result, "\n")
        _print_node(io, root, 0)
        print(io, "\n\n")
        foreach(child -> _print_tree(io, child, 0), _children(root))
    end
end

"""
    print_trees(trees::Vector{RootNode}, queries_text::Vector{String}, results::Vector{Bool})::String
    print_trees(trees::Vector{String})::String

Describe the trees of several queries, separated by lines of stars.
"""
function print_trees(trees::Vector{RootNode}, queries_text::Vector{String}, results::Vector{Bool})::String
    return print_trees(String[print_tree(tree, text, result) for (tree, text, result) in zip(trees, queries_text, results)])
end

function print_trees(trees::Vector{String})::String
    stars = "***************************\n"
    return join(tree * "\n\n\n" * stars^3 * "\n\n" for tree in trees)
end

"""
    count_nodes(root::Node)::Int

The number of nodes of a tree.
"""
count_nodes(root::Node)::Int = 1 + sum(count_nodes, _children(root); init=0)

"""
    depth_of_tree(root::Node)::Int

The number of nodes on the longest path from `root` to a leaf.
"""
depth_of_tree(root::Node)::Int = 1 + maximum(depth_of_tree, _children(root); init=0)

"""
    max_time(root::Node)::Float64

The latest time at which a path of the tree ends.
"""
function max_time(root::Node)::Float64
    children = _children(root)
    isempty(children) || return maximum(max_time, children)
    return root isa RootNode ? 0.0 : round4(root.config.global_clock)
end
