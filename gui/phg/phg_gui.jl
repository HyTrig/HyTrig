"""
    PHG GUI

This file contains all definitions related to Polynomial Hybrid Games in the GUI of HyTrig.
The editor has the same tabs as the HGT editor, without triggers.

# Global variables:
- `phg_models::JuliaPropertyMap`: A map to store item models and termination conditions of PHG objects.

# Authors:
-
"""

"""
    phg_models::JuliaPropertyMap

A map to store item models and termination conditions of PHG objects.
"""
phg_models::JuliaPropertyMap = JuliaPropertyMap()

include("phg_objects.jl")
include("phg_functions.jl")

# Start with the jump example, as the HGT editor starts with an example game
phg_load(joinpath(@__DIR__, "../../examples/phg/jump.json"))
