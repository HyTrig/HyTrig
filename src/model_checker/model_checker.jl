"""
    model_checker.jl

The module of the two model checkers. The checker for Hybrid Games with Triggers follows
the plays numerically, the checker for Polynomial Hybrid Games is exact.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

module ModelChecker

using DifferentialEquations, Match, Reexport, DataStructures
using DifferentialEquations.SciMLBase: check_error
using FunctionWrappers: FunctionWrapper

include("../hybrid_atl/hybrid_atl.jl")
@reexport using .HybridATL

include("../real_arithmetic/real_arithmetic.jl")
import .RealArithmetic as RA

include("evaluation.jl")
include("evolution.jl")
include("hgt/hgt_checker.jl")
include("phg/phg_checker.jl")

end
