"""
    PHG Functions

This file contains all functions related to the Polynomial Hybrid Games (PHG)
editor in the HyTrig GUI. Field checks use the PHG parser, so the GUI accepts
exactly the syntax of the model checker.

# Functions:
- `phg_name_available(name)::Bool`: Check whether a name is valid and unused.
- `phg_is_formula(text, level)::Bool`: Check whether a formula is valid at a given level.
- `phg_is_condition(text, condition)::Bool`: Check a numeric termination condition.
- `phg_rename(kind, old, new)`, `phg_removed(kind, name)`: Keep the references of edges consistent.
- `phg_document()`: The current game as a PHG JSON document.
- `phg_save(path)::String`, `phg_load(path)::String`, `phg_clear()`: Save, load or clear a game.
- `phg_verify(seconds)::String`, `phg_poll()::String`, `phg_results_current()::Bool`: Verification.

# Authors:
-
"""

_phg_names(list) = String[x.name for x in list]

"""
    phg_name_available(name)::Bool

Check whether `name` is a valid name that no action, agent, variable or location uses.
"""
function phg_name_available(name)::Bool
    name = _qml_string(name)
    return HgtMc._is_phg_name(name) &&
        !any(x -> x.name == name, [phg_action_list; phg_agent_list; phg_variable_list; phg_location_list])
end

"""
    phg_is_formula(text, level)::Bool

Check whether `text` is a valid `constraint`, `state` or `strategy` formula. The
level `jump` is a constraint that may also use primed variables.
"""
function phg_is_formula(text, level)::Bool
    text, level = _qml_string(text), _qml_string(level)
    variables = _phg_names(phg_variable_list)
    level == "jump" && append!(variables, variables .* "'")
    bindings = Bindings(_phg_names(phg_agent_list), _phg_names(phg_location_list), variables)
    parse_level = level == "strategy" ? strategy : level == "state" ? state : constraint
    return _accepts(() -> (parse_polynomial(text, bindings, parse_level); true))
end

"""
    phg_is_condition(text, condition)::Bool

Check the value of `time_bound`, `max_steps`, `min_time` or `moves`. Only the time bound is required.
"""
function phg_is_condition(text, condition)::Bool
    text, condition = strip(_qml_string(text)), _qml_string(condition)
    isempty(text) && return condition != "time_bound"
    return _accepts() do
        condition == "time_bound" ? parse_rational(text) >= 0 :
        condition == "min_time" ? parse_rational(text) > 0 :
        Base.parse(Int, text) >= (condition == "moves" ? 1 : 0)
    end
end

# An action may share its name with a location, agent or variable.
function phg_rename(kind, old, new)
    kind, old, new = _qml_string(kind), _qml_string(old), _qml_string(new)
    fields = kind == "location" ? (:source, :target) :
             kind == "action" ? (:action,) : kind == "agent" ? (:agent,) : ()
    changed = false
    for edge in phg_edge_list, field in fields
        getfield(edge, field) == old || continue
        setfield!(edge, field, new)
        changed = true
    end
    changed && QML.force_model_update(phg_models["edges"])
    return
end

phg_removed(kind, name) = phg_rename(kind, name, "")

"""
    phg_document()::OrderedDict{String, Any}

The current game as a PHG JSON document. Numbers are written as strings, and
optional termination conditions only if they are set.
"""
function phg_document()::OrderedDict{String, Any}
    or_true(text) = isempty(strip(text)) ? "true" : text
    document = OrderedDict{String, Any}("game_type" => "PHG")
    description = _qml_string(phg_models["description"])
    isempty(description) || (document["description"] = description)
    document["agents"] = [(; x.name) for x in phg_agent_list]
    document["actions"] = [(; x.name) for x in phg_action_list]
    document["variables"] = [(; x.name, constraint=or_true(x.constraint)) for x in phg_variable_list]
    document["locations"] = [
        (; x.name, x.initial, invariant=or_true(x.invariant), flow=or_true(x.flow)) for x in phg_location_list
    ]
    document["edges"] = [
        (; x.source, x.target, x.agent, x.action, guard=or_true(x.guard), jump=or_true(x.jump)) for x in phg_edge_list
    ]
    document["queries"] = [(; x.formula) for x in phg_query_list]
    conditions = OrderedDict(key => _qml_string(phg_models[key]) for key in PHG_CONDITIONS)
    document["termination_conditions"] = filter(((key, value),) -> key == "time_bound" || !isempty(strip(value)), conditions)
    return document
end

"""
    phg_save(path)::String

Save the current game to `path`, even if some fields are still invalid.
Returns `""` on success and an error message otherwise.
"""
phg_save(path)::String = _write_file(() -> sprint(JSON3.pretty, JSON3.write(phg_document())) * "\n", path)

"""
    phg_load(path)::String

Load a game from `path`. Invalid formulas are loaded and marked in the GUI. Returns
`""` on success and an error message otherwise. The current game is only replaced
if the whole file could be read.
"""
function phg_load(path)::String
    local lists, conditions, description
    try
        data = read_exact_json(read(_file_path(path), String))
        get(data, "game_type", "") == "PHG" || return "not a Polynomial Hybrid Game"
        any(agent -> haskey(agent, "triggers"), data["agents"]) &&
            return "this file uses the old PHG format with triggers, see PHG.md"
        HgtMc._phg_schema(data)
        lists = (
            (phg_agent_list, [QPHGAgent(x["name"]) for x in data["agents"]], "agents"),
            (phg_action_list, [QPHGAction(x["name"]) for x in data["actions"]], "actions"),
            (phg_variable_list, [QPHGVariable(x["name"], get(x, "constraint", "")) for x in data["variables"]], "variables"),
            (phg_location_list, [
                QPHGLocation(x["name"], get(x, "initial", false), get(x, "invariant", ""), get(x, "flow", "")) for x in data["locations"]
            ], "locations"),
            (phg_edge_list, [
                QPHGEdge(x["source"], x["target"], get(x, "guard", ""), x["agent"], x["action"], get(x, "jump", "")) for x in data["edges"]
            ], "edges"),
            (phg_query_list, [QPHGQuery(x["formula"], "") for x in data["queries"]], "queries"),
        )
        conditions = String[get(data["termination_conditions"], key, "") for key in PHG_CONDITIONS]
        description = String(get(data, "description", ""))
    catch e
        e isa InterruptException && rethrow()
        return "invalid JSON file for Polynomial Hybrid Games: " * sprint(showerror, e)
    end
    foreach(list -> _replace_list!(phg_models, list...), lists)
    for (key, value) in zip(PHG_CONDITIONS, conditions)
        phg_models[key] = value
    end
    phg_models["description"] = description
    return ""
end

"""
    phg_clear()

Remove all elements and termination conditions of the current game.
"""
function phg_clear()
    for (list, name) in ((phg_agent_list, "agents"), (phg_action_list, "actions"), (phg_variable_list, "variables"),
                         (phg_location_list, "locations"), (phg_edge_list, "edges"), (phg_query_list, "queries"))
        _replace_list!(phg_models, list, [], name)
    end
    for key in (PHG_CONDITIONS..., "description")
        phg_models[key] = ""
    end
end

"The running verification task."
const phg_task = Ref{Union{Nothing, Task}}(nothing)

"The JSON source of the game that was verified last."
const phg_snapshot = Ref("")

_phg_source() = JSON3.write(phg_document())

"""
    phg_verify(seconds)::String

Start checking all queries of the current game in a background task, with a limit of
`seconds` for the whole check. Returns `""` if the check was started and an error
message otherwise.
"""
function phg_verify(seconds)::String
    task = phg_task[]
    !isnothing(task) && !istaskdone(task) && return "A check is already running."
    try
        source = _phg_source()
        game, termination_conditions, queries, _ = parse_phg_text(source)
        isempty(queries) && return "Add a query before verifying."
        limit = tryparse(Int, _qml_string(seconds))
        !isnothing(limit) && limit > 0 || return "Use a positive timeout in seconds."
        phg_snapshot[] = source
        phg_task[] = @async first(check_queries(game, termination_conditions, queries; timeout=limit))
        return ""
    catch e
        e isa InterruptException && rethrow()
        return sprint(showerror, e)
    end
end

"""
    phg_poll()::String

Poll the verification task. Returns `""` while it runs. Otherwise returns a JSON
object with `status` (`done`, `changed` or `error`), the per-query `results`
and a `message`.
"""
function phg_poll()::String
    yield()
    task = phg_task[]
    (isnothing(task) || !istaskdone(task)) && return ""
    phg_task[] = nothing
    try
        results = string.(fetch(task))
        phg_results_current() || return JSON3.write((status="changed", results=String[],
            message="The game changed during verification. Verify again."))
        failed = filter(r -> !(r in ("true", "false")), results)
        message = isempty(failed) ? "Verified $(length(results)) queries." : "Inconclusive, $(first(failed))"
        return JSON3.write((status="done", results, message))
    catch e
        e isa InterruptException && rethrow()
        return JSON3.write((status="error", results=String[], message=sprint(showerror, e)))
    end
end

"""
    phg_results_current()::Bool

Whether the current game is the one that was verified last.
"""
phg_results_current()::Bool = !isempty(phg_snapshot[]) && _accepts(() -> _phg_source() == phg_snapshot[])
