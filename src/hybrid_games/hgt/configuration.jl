"""
    configuration.jl

Configurations of a Hybrid Game with Triggers.

# Types:
- `Configuration`: A location with the values of the variables and the time.

# Functions:
- `initial_configuration(game::HGT_Game)::Configuration`: The configuration in which plays start.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

export Configuration, initial_configuration

"""
    Configuration(location::Location, valuation::Valuation, global_clock::Float64)

A configuration of a game: the location, the values of the variables and the time since
the start of the play.
"""
struct Configuration <: State
    location::Location
    valuation::Valuation
    global_clock::Float64
end

"""
    initial_configuration(game::HGT_Game)::Configuration

The configuration in which every play of `game` starts.
"""
function initial_configuration(game::HGT_Game)::Configuration
    Configuration(game.initial_location, 
                  game.initial_valuation,
                  0.0)
end

# Configurations are equal if their contents are. Locations are compared by name.
Base.:(==)(x::Configuration, y::Configuration) = (
    x.location.name == y.location.name &&
    x.valuation == y.valuation &&
    x.global_clock == y.global_clock
)
