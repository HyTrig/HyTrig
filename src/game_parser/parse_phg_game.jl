"""
    PHG Game Parser

This file contains the functions to parse a JSON file containing a game description of a Polynomial Hybrid Game.

# Functions:
- `parse_phg_game(json_file)`: Parse a PHG game from a JSON file.
- `parse_phg_text(source)`: Parse a PHG game from JSON text.
- `read_exact_json(source)`: Read JSON without rounding numbers.

# Authors:
-
"""

export parse_phg_game, parse_phg_text, read_exact_json

"""
    read_exact_json(source::AbstractString)

Read JSON and return every number as its source text, so that no constant is rounded.
"""
function read_exact_json(source::AbstractString)
    token = r"\"(?:[^\"\\]|\\.)*\"|-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?"
    return JSON3.read(replace(source, token => t -> startswith(t, '"') ? t : "\"$t\""))
end

const PHG_RESERVED = ("true", "false", "deadlock", "Deadlock")

_is_phg_name(name) = name isa AbstractString && occursin(r"^[A-Za-z][A-Za-z0-9_]*\z", name) && !(name in PHG_RESERVED)

# Reject unknown fields, so that a misspelled or outdated field is never ignored
function _check_fields(object, element, required, optional=())
    object isa AbstractDict || throw(ArgumentError("$element must be an object"))
    names = String.(collect(keys(object)))
    allunique(names) || throw(ArgumentError("$element has a repeated field"))
    for name in names
        name in required || name in optional || throw(ArgumentError("$element has the unknown field \"$name\""))
    end
    for name in required
        haskey(object, name) || throw(ArgumentError("$element has no field \"$name\""))
    end
    return object
end

# Editors can load draft formulas, but must never silently discard a misspelled field.
function _phg_schema(data)
    data = _check_fields(data, "the game",
        ("game_type", "agents", "actions", "variables", "locations", "edges", "queries", "termination_conditions"),
        ("description",))
    data["game_type"] == "PHG" || throw(ArgumentError("expected game_type \"PHG\""))
    for (key, required, optional) in (
        ("agents", ("name",), ()), ("actions", ("name",), ()),
        ("variables", ("name",), ("constraint",)),
        ("locations", ("name",), ("initial", "invariant", "flow")),
        ("edges", ("source", "target", "agent", "action"), ("guard", "jump")),
        ("queries", ("formula",), ()))
        data[key] isa AbstractVector || throw(ArgumentError("$key must be an array"))
        for (i, entry) in enumerate(data[key])
            _check_fields(entry, "$key[$i]", required, optional)
        end
    end
    _check_fields(data["termination_conditions"], "termination_conditions",
        ("time_bound",), ("max_steps", "state_formula", "min_time", "moves"))
    return data
end

function _names(data, key)::Vector{String}
    names = map(data[key]) do object
        name = object["name"]
        _is_phg_name(name) || throw(ArgumentError("'$name' is not a valid name in $key"))
        String(name)
    end
    allunique(names) || throw(ArgumentError("$key contains a repeated name"))
    return names
end

function _find(name, names, kind)::Int
    index = findfirst(==(name), names)
    isnothing(index) && throw(ArgumentError("undeclared $kind '$name'"))
    return index
end

_optional_field(object, name, convert) = isempty(strip(get(object, name, ""))) ? nothing : convert(object[name])

"""
    parse_phg_game(json_file::AbstractString)::Tuple{PHG_Game, PHG_Termination_Conditions, Vector{Strategy_Formula}, Vector{String}}

Parse a PHG game from a JSON file. As for HGT, the termination conditions and the
queries are not part of the game.

# Arguments
- `json_file::AbstractString`: Path to the JSON file containing the game description.
"""
parse_phg_game(json_file::AbstractString) = parse_phg_text(read(json_file, String))

"""
    parse_phg_text(source::AbstractString)

Parse a PHG game from JSON text. See `parse_phg_game`.
"""
function parse_phg_text(source::AbstractString)::Tuple{PHG_Game, PHG_Termination_Conditions, Vector{Strategy_Formula}, Vector{String}}
    data = _phg_schema(read_exact_json(source))
    agent_names, action_names, variable_names, location_names =
        (_names(data, key) for key in ("agents", "actions", "variables", "locations"))
    allunique([agent_names; variable_names; location_names]) ||
        throw(ArgumentError("agents, variables and locations must have different names"))
    isempty(agent_names) && throw(ArgumentError("the game has no agent"))

    bindings = Bindings(agent_names, location_names, variable_names)
    jump_bindings = Bindings(agent_names, location_names, [variable_names; variable_names .* "'"])
    initial_valuation = Initial_Valuation(
        Variable(var["name"]) => parse_polynomial(get(var, "constraint", ""), bindings, constraint) for var in data["variables"]
    )
    locations = PHG_Location[
        PHG_Location(
            Symbol(loc["name"]),
            parse_polynomial(get(loc, "invariant", ""), bindings, constraint),
            parse_polynomial(get(loc, "flow", ""), bindings, constraint)
        ) for loc in data["locations"]
    ]
    initial = findall(loc -> get(loc, "initial", false) === true, data["locations"])
    length(initial) == 1 || throw(ArgumentError("exactly one location must be initial, found $(length(initial))"))

    edges = PHG_Edge[]
    for (i, edge) in enumerate(data["edges"])
        push!(edges, PHG_Edge(
            Symbol(i),
            locations[_find(edge["source"], location_names, "location")],
            locations[_find(edge["target"], location_names, "location")],
            parse_polynomial(get(edge, "guard", ""), bindings, constraint),
            Decision(
                Agent(agent_names[_find(edge["agent"], agent_names, "agent")]),
                Action(action_names[_find(edge["action"], action_names, "action")])
            ),
            parse_polynomial(get(edge, "jump", ""), jump_bindings, constraint)
        ))
    end
    game = PHG_Game(locations, locations[only(initial)], initial_valuation,
                    Agent.(agent_names), Action.(action_names), edges)

    conditions = data["termination_conditions"]
    termination_conditions = PHG_Termination_Conditions(
        parse_rational(conditions["time_bound"]),
        _optional_field(conditions, "max_steps", x -> Base.parse(Int64, x)),
        parse_polynomial(get(conditions, "state_formula", ""), bindings, state),
        _optional_field(conditions, "min_time", parse_rational),
        _optional_field(conditions, "moves", x -> Base.parse(Int64, x))
    )
    texts = String[query["formula"] for query in data["queries"]]
    queries = Strategy_Formula[parse_polynomial(text, bindings, strategy) for text in texts]
    return game, termination_conditions, queries, texts
end
