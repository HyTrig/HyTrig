"""
    hgt_checker.jl

The model checker for Hybrid Games with Triggers: jumps, the game tree, the times at
which triggers become true, and the search that decides a query.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

include("transitions.jl")
include("node.jl")
include("enclosures.jl")
include("time_to_trigger.jl")
include("model_checking.jl")
