"""
    HGT Game Parser

This file contains the functions to parse a JSON file containing a game description of a Hybrid
Game with Triggers. The whole description is checked, so that a mistake is reported where it is
and neither ignored nor found during the verification.

# Functions:
- `parse_hgt_game(json_file)`: Parse a HGT game from a JSON file.
- `parse_hgt_text(source)`: Parse a HGT game from JSON text.

# Authors:
- 
"""

export parse_hgt_game, parse_hgt_text

_hgt_error(message) = throw(ArgumentError(message))

"The field `name` of a JSON object that is described by `element` in error messages."
function _hgt_field(object, element, name)
    object isa AbstractDict || _hgt_error("$element must be an object")
    haskey(object, name) || _hgt_error("$element has no field \"$name\"")
    return object[name]
end

function _hgt_array(object, element, name)
    array = _hgt_field(object, element, name)
    array isa AbstractVector || _hgt_error("\"$name\" of $element must be an array")
    return array
end

# Numbers may also be written without quotes
function _hgt_text(object, element, name)::String
    value = _hgt_field(object, element, name)
    value isa AbstractString || value isa Real && !(value isa Bool) || _hgt_error("\"$name\" of $element must be a string")
    return string(value)
end

function _hgt_names(data, key, kind)::Vector{String}
    names = String[_hgt_text(object, "$kind $i", "name") for (i, object) in enumerate(_hgt_array(data, "the game", key))]
    seen = Set{String}()
    for (i, name) in enumerate(names)
        is_name(name) || _hgt_error("'$name' is not a valid name of $kind $i. Names consist of letters, digits and " *
                                    "underscores, start with a letter and are no keyword")
        name in seen && _hgt_error("there is more than one $kind '$name'")
        push!(seen, name)
    end
    return names
end

function _hgt_declared(object, element, field, names, kind)::String
    name = _hgt_text(object, element, field)
    name in names || _hgt_error("$element has the undeclared $kind '$name'")
    return name
end

"Parse a formula and name the element that contains it if this fails."
function _hgt_formula(text::String, element, bindings::Bindings, level::ParseLevel)
    if level == expression
        number = tryparse(Float64, text)
        if !isnothing(number)
            isfinite(number) || _hgt_error("$element must be finite")
            return Const(number)
        end
    end
    try
        return parse(text, bindings, level)
    catch e
        e isa Union{ParseError, TokenizeError} || rethrow()
        _hgt_error("$element: $(sprint(showerror, e))")
    end
end

_hgt_formula(object, element, field, bindings::Bindings, level::ParseLevel) =
    _hgt_formula(_hgt_text(object, element, field), "\"$field\" of $element", bindings, level)

function _hgt_assignment(object, element, field, bindings::Bindings)::Assignment
    result = Assignment()
    for (i, entry) in enumerate(_hgt_array(object, element, field))
        name = _hgt_declared(entry, "$field $i of $element", "variable", bindings.variables, "variable")
        haskey(result, Variable(name)) && _hgt_error("the $field of $element assigns the variable '$name' more than once")
        result[Variable(name)] = _hgt_formula(entry, "$field of $name in $element", "expression", bindings, expression)
    end
    return result
end

# Initial expressions can only refer to variables already assigned.
function _hgt_initial(text::String, valuation::Valuation, element)
    number = tryparse(Float64, text)
    if !isnothing(number)
        isfinite(number) || _hgt_error("the initial value of $element is not a finite number")
        return number
    end
    bindings = Bindings([], [], String.(collect(keys(valuation))))
    try
        return evaluate(_hgt_formula(text, "the initial value of $element", bindings, expression), valuation)
    catch e
        e isa Union{DomainError, DivideError, OverflowError} || rethrow()
        _hgt_error("the initial value of $element is not a finite number: $(sprint(showerror, e))")
    end
end

function _hgt_valuation(data, variable_names)::Valuation
    valuation = Valuation()
    for (i, name) in enumerate(variable_names)
        element = "variable '$name'"
        text = _hgt_text(data["variables"][i], element, "expression")
        valuation[Variable(name)] = _hgt_initial(text, valuation, element)
    end
    return valuation
end

function _hgt_limit(conditions, name, type)
    text = _hgt_text(conditions, "termination_conditions", name)
    value = tryparse(type, text)
    isnothing(value) && _hgt_error("\"$name\" must be $(type <: Integer ? "an integer" : "a number"), found '$text'")
    isfinite(value) || _hgt_error("\"$name\" must be finite")
    value >= 0 || _hgt_error("\"$name\" must not be negative")
    return value
end

"""
    parse_hgt_game(json_file::AbstractString)::Tuple{HGT_Game, Termination_Conditions, Vector{Strategy_Formula}, Vector{String}}

Parse a HGT game from a JSON file. Returns the game, the termination conditions, the queries and
the text of the queries. Throws an `ArgumentError` that describes the first mistake.

# Arguments
- `json_file::AbstractString`: Path to the JSON file containing the game description.
"""
parse_hgt_game(json_file::AbstractString) = parse_hgt_text(read(json_file, String))

"""
    parse_hgt_text(source::AbstractString)

Parse a HGT game from JSON text. See `parse_hgt_game`.
"""
function parse_hgt_text(source::AbstractString)::Tuple{HGT_Game, Termination_Conditions, Vector{Strategy_Formula}, Vector{String}}
    data = JSON3.read(source)
    _hgt_field(data, "the game", "game_type") == "HGT" || _hgt_error("expected game_type \"HGT\"")

    agent_names = _hgt_names(data, "agents", "agent")
    action_names = _hgt_names(data, "actions", "action")
    variable_names = _hgt_names(data, "variables", "variable")
    location_names = _hgt_names(data, "locations", "location")
    for (names, others, kinds) in ((agent_names, variable_names, "an agent and a variable"),
                                   (agent_names, location_names, "an agent and a location"),
                                   (location_names, variable_names, "a location and a variable"))
        for name in names
            name in others && _hgt_error("the name '$name' is used for $kinds")
        end
    end
    # Invariants and flows do not depend on the location
    bindings = Bindings(agent_names, String[], variable_names)
    query_bindings = Bindings(agent_names, location_names, variable_names)
    initial_valuation = _hgt_valuation(data, variable_names)

    initial = Int[]
    locations = HGT_Location[]
    for (i, loc) in enumerate(data["locations"])
        element = "location '$(location_names[i])'"
        get(loc, "initial", false) === true && push!(initial, i)
        push!(locations, HGT_Location(
            Symbol(location_names[i]),
            _hgt_formula(loc, element, "invariant", bindings, constraint),
            _hgt_assignment(loc, element, "flow", bindings)
        ))
    end
    length(initial) == 1 || _hgt_error("exactly one location must be initial, found $(length(initial))")

    find_location(name) = locations[findfirst(==(name), location_names)]
    edges = HGT_Edge[]
    for (i, edge) in enumerate(_hgt_array(data, "the game", "edges"))
        element = "edge $i"
        source = _hgt_declared(edge, element, "source", location_names, "location")
        target = _hgt_declared(edge, element, "target", location_names, "location")
        element = "edge $i from '$source' to '$target'"
        push!(edges, HGT_Edge(
            Symbol(i),
            find_location(source),
            find_location(target),
            _hgt_formula(edge, element, "guard", bindings, constraint),
            Decision(
                Agent(_hgt_declared(edge, element, "agent", agent_names, "agent")),
                Action(_hgt_declared(edge, element, "action", action_names, "action"))
            ),
            _hgt_assignment(edge, element, "jump", bindings)
        ))
    end

    triggers = Dict{Agent, Vector{Constraint}}()
    for (i, trigger) in enumerate(_hgt_array(data, "the game", "triggers"))
        agent = Agent(_hgt_declared(trigger, "trigger $i", "agent", agent_names, "agent"))
        push!(get!(triggers, agent, Constraint[]), _hgt_formula(trigger, "trigger $i", "trigger", bindings, constraint))
    end

    game = HGT_Game(locations, locations[only(initial)], initial_valuation,
                    Agent.(agent_names), Action.(action_names), edges, triggers)

    conditions = _hgt_field(data, "the game", "termination_conditions")
    termination_conditions = Termination_Conditions(
        _hgt_limit(conditions, "time_bound", Float64),
        _hgt_limit(conditions, "max_steps", Int64),
        _hgt_formula(conditions, "termination_conditions", "state_formula", query_bindings, state)
    )
    texts = String[_hgt_text(query, "query $i", "formula") for (i, query) in enumerate(_hgt_array(data, "the game", "queries"))]
    queries = Strategy_Formula[_hgt_formula(text, "query $i", query_bindings, strategy) for (i, text) in enumerate(texts)]
    return game, termination_conditions, queries, texts
end
