"""
    Game Parser

This file combines the game parsers for all supported games: Hybrid Games with
Triggers (HGT, `parse_hgt_game`) and Polynomial Hybrid Games (PHG, `parse_phg_game`).

# Functions:
- `read_game_type(json_file::String)::String`: The `game_type` field of a game file.

# Authors:
- 
"""

export read_game_type

include("parse_hgt_game.jl")
include("parse_phg_game.jl")

"""
    read_game_type(json_file::String)::String

Return the `game_type` field of the JSON game file `json_file`, e.g. `"HGT"` or
`"PHG"`. Throws an `ArgumentError` if the file is not a JSON object with a string
`game_type`.
"""
function read_game_type(json_file::String)::String
    data = read_exact_json(read(json_file, String))
    if !(data isa AbstractDict) || !haskey(data, "game_type") || !(data["game_type"] isa AbstractString)
        throw(ArgumentError("$json_file has no \"game_type\" field"))
    end
    return String(data["game_type"])
end
