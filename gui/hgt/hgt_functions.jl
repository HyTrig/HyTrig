"""
    HGT Functions

This file contains all functions related to the Hybrid Games with Triggers (HGT) editor in the
HyTrig GUI. A game is verified as the JSON document that would be saved, so the GUI and the
command line accept the same games and give the same answers.

# Functions:
- `hgt_name_available(name)::Bool`: Check whether a name is valid and unused.
- `hgt_is_formula(text, level)::Bool`: Check whether a formula is valid at a given level.
- `hgt_is_closed(text, i)::Bool`: Check the initial value of a variable.
- `hgt_rename(kind, old, new)`, `hgt_removed(kind, name)`: Keep references consistent.
- `hgt_document()`: The current game as an HGT JSON document.
- `hgt_save(path)::String`, `hgt_load(path)::String`, `hgt_clear()`: Save, load or clear a game.
- `hgt_verify()::String`, `hgt_poll()::String`, `hgt_cancel()`, `hgt_results_current()::Bool`: Verification.
- `hgt_set_tree(i)::Bool`, `hgt_up_tree()::Bool`, `hgt_down_tree(i, j)::Bool`: Move in the game trees.
- `hgt_save_tree(path)::String`, `hgt_save_trees(path)::String`: Save the game trees.

# Authors:
-
"""

_hgt_names(list) = String[x.name for x in list]

"""
    hgt_name_available(name)::Bool

Check whether `name` is a valid name that no action, agent, variable or location uses.
"""
function hgt_name_available(name)::Bool
    name = _qml_string(name)
    return is_name(name) &&
        !any(x -> x.name == name, [hgt_action_list; hgt_agent_list; hgt_variable_list; hgt_location_list])
end

const HGT_LEVELS = Dict("expression" => expression, "constraint" => constraint, "state" => state, "strategy" => strategy)

"""
    hgt_is_formula(text, level)::Bool

Check whether `text` is a valid `expression`, `constraint`, `state` or `strategy` formula.
"""
function hgt_is_formula(text, level)::Bool
    bindings = Bindings(_hgt_names(hgt_agent_list), _hgt_names(hgt_location_list), _hgt_names(hgt_variable_list))
    return _accepts(() -> (HgtMc._hgt_formula(_qml_string(text), "editor field", bindings, HGT_LEVELS[_qml_string(level)]); true))
end

"""
    hgt_is_closed(text, i)::Bool

Check whether `text` is a valid initial value of the variable with the index `i`, counted from
0. It may only use the variables before it.
"""
function hgt_is_closed(text, i)::Bool
    return _accepts() do
        value = _qml_string(text)
        number = tryparse(Float64, value)
        isnothing(number) || return isfinite(number)
        valuation = Valuation()
        for x in Iterators.take(hgt_variable_list, clamp(i, 0, length(hgt_variable_list)))
            valuation[Symbol(x.name)] = HgtMc._hgt_initial(x.expression, valuation, x.name)
        end
        HgtMc._hgt_initial(value, valuation, "editor field")
        true
    end
end

# --------------------------------------------------------------------------- #
# References
# --------------------------------------------------------------------------- #

_assignments(model) = [model[i] for i in 1:length(model)]

# Apply `f` to the fields of all elements of a list and refresh the view if one changed.
function _hgt_update_fields!(f, list, fields, name)
    changed = false
    for element in list, field in fields
        value = f(getfield(element, field))
        changed |= value != getfield(element, field)
        setfield!(element, field, value)
    end
    changed && QML.force_model_update(hgt_models[name])
    return
end

# Apply `f` to the assignments of all flows and jumps that mention `variable`. The model of a list
# is replaced, because the list may not be displayed at the moment.
function _hgt_update_assignments!(f, variable)
    for (list, field, name) in ((hgt_location_list, :flow, "locations"), (hgt_edge_list, :jump, "edges"))
        changed = false
        for element in list
            assignments = _assignments(getfield(element, field))
            any(x -> x.variable == variable, assignments) || continue
            setfield!(element, field, JuliaItemModel(f(assignments)))
            changed = true
        end
        changed && QML.force_model_update(hgt_models[name])
    end
end

"""
    hgt_rename(kind, old, new)

Update all references to an element that was renamed. `kind` is `agent`, `action`, `location` or
`variable`. Formulas are not changed; the editor marks those that are no longer valid.
"""
function hgt_rename(kind, old, new)
    kind, old, new = _qml_string(kind), _qml_string(old), _qml_string(new)
    rename(x) = x == old ? new : x
    if kind == "agent"
        _hgt_update_fields!(rename, hgt_trigger_list, (:agent,), "triggers")
        _hgt_update_fields!(rename, hgt_edge_list, (:agent,), "edges")
    elseif kind == "action"
        _hgt_update_fields!(rename, hgt_edge_list, (:action,), "edges")
    elseif kind == "location"
        _hgt_update_fields!(rename, hgt_edge_list, (:source, :target), "edges")
    elseif kind == "variable"
        # Identity assignments such as x := x stay identities
        _hgt_update_assignments!(old) do assignments
            [x.variable == old ? typeof(x)(new, rename(x.expression)) : x for x in assignments]
        end
    end
    return
end

"""
    hgt_removed(kind, name)

Clear all references to an element that was removed, and remove the assignments to a removed
variable. `kind` is as in [`hgt_rename`](@ref).
"""
function hgt_removed(kind, name)
    if _qml_string(kind) == "variable"
        name = _qml_string(name)
        _hgt_update_assignments!(assignments -> filter(x -> x.variable != name, assignments), name)
    else
        hgt_rename(kind, name, "")
    end
    return
end

# --------------------------------------------------------------------------- #
# Files
# --------------------------------------------------------------------------- #

const HGT_CONDITIONS = ("time_bound", "max_steps", "state_formula")

"""
    hgt_document()::OrderedDict{String, Any}

The current game as an HGT JSON document.
"""
function hgt_document()::OrderedDict{String, Any}
    assignments(model) = [(; x.variable, x.expression) for x in _assignments(model)]
    document = OrderedDict{String, Any}(
        "game_type" => "HGT",
        "agents" => [(; x.name) for x in hgt_agent_list],
        "actions" => [(; x.name) for x in hgt_action_list],
        "variables" => [(; x.name, x.expression) for x in hgt_variable_list],
        "triggers" => [(; x.agent, x.trigger) for x in hgt_trigger_list],
        "locations" => [(; x.name, x.initial, x.invariant, flow=assignments(x.flow)) for x in hgt_location_list],
        "edges" => [
            (; x.source, x.target, x.guard, x.agent, x.action, jump=assignments(x.jump)) for x in hgt_edge_list
        ],
        "queries" => [(; x.formula) for x in hgt_query_list],
        "termination_conditions" => OrderedDict(key => _qml_string(hgt_models[key]) for key in HGT_CONDITIONS),
    )
    isnothing(hgt_description[]) || (document["description"] = hgt_description[])
    return document
end

# The editor has no description widget. Preserve the metadata on round trips.
const hgt_description = Ref{Union{String, Nothing}}(nothing)

_hgt_source() = JSON3.write(hgt_document())

"""
    hgt_save(path)::String

Save the current game to `path`, even if some fields are still invalid.
Returns `""` on success and an error message otherwise.
"""
hgt_save(path)::String = _write_file(() -> sprint(JSON3.pretty, _hgt_source()) * "\n", path)

"""
    hgt_load(path)::String

Load a game from `path`. Invalid formulas are loaded and marked in the GUI. Returns `""` on
success and an error message otherwise. The current game is only replaced if the whole file
could be read.
"""
function hgt_load(path)::String
    local lists, conditions, description
    try
        data = JSON3.read(read(_file_path(path), String))
        data isa AbstractDict && get(data, "game_type", "") == "HGT" || return "not a Hybrid Game with Triggers"
        # As in the parser, numbers may be written without quotes
        description = haskey(data, "description") ? String(data["description"]) : nothing
        text(object, field) = HgtMc._hgt_text(object, "editor input", field)
        assignments(type, list) = JuliaItemModel(type[type(text(x, "variable"), text(x, "expression")) for x in list])
        lists = (
            (hgt_agent_list, [QHGTAgent(text(x, "name")) for x in data["agents"]], "agents"),
            (hgt_action_list, [QHGTAction(text(x, "name")) for x in data["actions"]], "actions"),
            (hgt_variable_list, [QHGTVariable(text(x, "name"), text(x, "expression")) for x in data["variables"]], "variables"),
            (hgt_trigger_list, [QHGTTrigger(text(x, "agent"), text(x, "trigger")) for x in data["triggers"]], "triggers"),
            (hgt_location_list, [
                QHGTLocation(text(x, "name"), get(x, "initial", false) === true, text(x, "invariant"),
                             assignments(QHGTFlow, x["flow"])) for x in data["locations"]
            ], "locations"),
            (hgt_edge_list, [
                QHGTEdge(text(x, "source"), text(x, "target"), text(x, "guard"), text(x, "agent"), text(x, "action"),
                         assignments(QHGTJump, x["jump"])) for x in data["edges"]
            ], "edges"),
            (hgt_query_list, [QHGTQuery(text(x, "formula"), "") for x in data["queries"]], "queries"),
        )
        conditions = String[text(data["termination_conditions"], key) for key in HGT_CONDITIONS]
    catch e
        e isa InterruptException && rethrow()
        reason = e isa KeyError ? "missing key \"$(e.key)\"" : sprint(showerror, e)
        return "invalid JSON file for Hybrid Games with Triggers: $reason"
    end
    _hgt_replace_game!(lists, conditions, description)
    return ""
end

"""
    hgt_clear()

Remove all elements and termination conditions of the current game.
"""
function hgt_clear()
    lists = ((hgt_agent_list, [], "agents"), (hgt_action_list, [], "actions"), (hgt_variable_list, [], "variables"),
             (hgt_trigger_list, [], "triggers"), (hgt_location_list, [], "locations"), (hgt_edge_list, [], "edges"),
             (hgt_query_list, [], "queries"))
    _hgt_replace_game!(lists, ("", "", ""))
    return
end

function _hgt_replace_game!(lists, conditions, description=nothing)
    hgt_description[] = description
    hgt_cancel()
    _hgt_reset_results!()
    foreach(list -> _replace_list!(hgt_models, list...), lists)
    for (key, value) in zip(HGT_CONDITIONS, conditions)
        hgt_models[key] = value
    end
end

# --------------------------------------------------------------------------- #
# Verification
# --------------------------------------------------------------------------- #

"Thrown in a verification task that was cancelled."
struct HGT_Cancelled <: Exception end

"A verification that runs in the background. Setting `cancelled` ends it soon."
struct HGT_Run
    task::Task
    cancelled::Ref{Bool}
end

"The running verification."
const hgt_run = Ref{Union{Nothing, HGT_Run}}(nothing)

"The JSON source of the game that was verified last."
const hgt_snapshot = Ref("")

"Longest time in seconds for which a verification keeps the GUI waiting."
const HGT_PAUSE_INTERVAL = 0.04

function _hgt_reset_results!()
    global current_query = -1
    empty!(hgt_tree)
    empty!(hgt_results)
    empty!(hgt_branch_list)
    QML.force_model_update(hgt_models["branches"])
    hgt_models["tree_location"] = ""
    hgt_snapshot[] = ""
    return
end

function _hgt_check(game, termination_conditions, queries, texts, cancelled)::Vector{HGT_Result}
    last_pause = Ref(time())
    function pause()
        if time() - last_pause[] > HGT_PAUSE_INTERVAL
            yield()
            last_pause[] = time()
        end
        cancelled[] && throw(HGT_Cancelled())
        return
    end
    return map(queries, texts) do query, text
        try
            result, tree, _ = check_query(game, termination_conditions, query; pause)
            HGT_Result(text, string(result), tree)
        catch e
            e isa Evolution_Error || rethrow()
            HGT_Result(text, sprint(showerror, e), nothing)
        end
    end
end

"""
    hgt_verify()::String

Start checking all queries of the current game in a background task. Returns `""` if the check
was started and an error message otherwise. The results of the last check are dropped.
"""
function hgt_verify()::String
    isnothing(hgt_run[]) || return "A check is already running."
    try
        source = _hgt_source()
        game, termination_conditions, queries, texts = parse_hgt_text(source)
        isempty(queries) && return "Add a query before verifying."
        _hgt_reset_results!()
        hgt_snapshot[] = source
        cancelled = Ref(false)
        hgt_run[] = HGT_Run(@async(_hgt_check(game, termination_conditions, queries, texts, cancelled)), cancelled)
        return ""
    catch e
        e isa InterruptException && rethrow()
        return e isa ArgumentError ? e.msg : sprint(showerror, e)
    end
end

"""
    hgt_cancel()

Stop the running verification, if there is one.
"""
function hgt_cancel()
    isnothing(hgt_run[]) || (hgt_run[].cancelled[] = true)
    hgt_run[] = nothing
    return
end

"""
    hgt_poll()::String

Poll the verification task. Returns `""` while it runs. Otherwise returns a JSON object with
`status` (`done`, `changed` or `error`), the `results` of all queries and a `message`.
"""
function hgt_poll()::String
    yield()
    run = hgt_run[]
    (isnothing(run) || !istaskdone(run.task)) && return ""
    hgt_run[] = nothing
    response(status, message, results=String[]) = JSON3.write((; status, results, message))
    istaskfailed(run.task) && return response("error", "The verification failed: $(sprint(showerror, run.task.result))")
    hgt_results_current() || return response("changed", "The game changed during verification. Verify again.")
    append!(hgt_results, fetch(run.task))
    append!(hgt_tree, fill(nothing, length(hgt_results)))
    total, failed = length(hgt_results), count(x -> isnothing(x.tree), hgt_results)
    message = failed == 0 ? "Verified $total queries." : "$failed of $total queries are inconclusive."
    return response("done", message, [x.answer for x in hgt_results])
end

"""
    hgt_results_current()::Bool

Whether the current game is the one that was verified last.
"""
hgt_results_current()::Bool = !isempty(hgt_snapshot[]) && _accepts(() -> _hgt_source() == hgt_snapshot[])

# --------------------------------------------------------------------------- #
# Game trees
# --------------------------------------------------------------------------- #

# The displayed node, or `nothing` if no tree is displayed.
_hgt_node() = 1 <= current_query <= length(hgt_tree) ? hgt_tree[current_query] : nothing

function _hgt_show!(node::GUINode)
    if isempty(node.branches) && !isempty(node.source.children)
        append!(node.branches, _get_next_layer(node.source, node))
    end
    hgt_tree[current_query] = node
    empty!(hgt_branch_list)
    append!(hgt_branch_list, QHGTBranch.(node.branches))
    hgt_models["tree_location"] = string(node.config.location.name)
    return true
end

"""
    hgt_set_tree(i)::Bool

Display the root of the tree of the query with the index `i`, counted from 0. Returns whether
the query has a tree.
"""
function hgt_set_tree(i)::Bool
    global current_query = Int(i) + 1
    if !checkbounds(Bool, hgt_results, current_query) || isnothing(hgt_results[current_query].tree)
        current_query = -1
        return false
    end
    return _hgt_show!(build_gui_tree(hgt_results[current_query].tree))
end

"""
    hgt_up_tree()::Bool

Display the parent of the displayed node. Returns whether there is one.
"""
function hgt_up_tree()::Bool
    node = _hgt_node()
    return !isnothing(node) && !isnothing(node.parent) && _hgt_show!(node.parent)
end

"""
    hgt_down_tree(i, j)::Bool

Display the action node `j` of branch `i` of the displayed node, both counted from 0. Returns
whether there is one.
"""
function hgt_down_tree(i, j)::Bool
    node = _hgt_node()
    i, j = Int(i) + 1, Int(j) + 1
    return !isnothing(node) && checkbounds(Bool, node.branches, i) &&
        checkbounds(Bool, node.branches[i].action_nodes, j) && _hgt_show!(node.branches[i].action_nodes[j])
end

_hgt_tree_text(result::HGT_Result) = print_tree(result.tree, result.formula, result.answer == "true")

"""
    hgt_save_tree(path)::String

Save the displayed game tree to a file. Returns `""` on success and an error message otherwise.
"""
hgt_save_tree(path)::String = isnothing(_hgt_node()) ? "There is no game tree." : _write_file(() -> _hgt_tree_text(hgt_results[current_query]), path)

"""
    hgt_save_trees(path)::String

Save the game trees of all queries to a file. Returns `""` on success and an error message
otherwise.
"""
function hgt_save_trees(path)::String
    decided = filter(x -> !isnothing(x.tree), hgt_results)
    isempty(decided) && return "There is no game tree."
    return _write_file(() -> print_trees(_hgt_tree_text.(decided)), path)
end
