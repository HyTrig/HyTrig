"""
    evolution.jl

The two ways in which the variables of a Hybrid Game with Triggers change: flows and
jumps.

# Functions:
- `discrete_evolution(valuation::Valuation, jump::Assignment)::Valuation`: Carry out a jump.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

# Shared ODE right-hand side for a flow whose variable derivatives have been
# precompiled into a `Vector{PartialFn}`. `p` carries the constant base valuation
# (`p.full`, in valuation order) and the compiled flow functions (`p.flow_fns`,
# in flow order, matching `u`). `PartialFn` is a concrete type, so the loop is
# type-stable and allocation-free regardless of how many flow variables there are.
function _flow_rhs!(du, u, p, t)
    flow_fns = p.flow_fns
    @inbounds for i in eachindex(flow_fns)
        du[i] = flow_fns[i](p.full, u)
    end
    return nothing
end

"""
    discrete_evolution(valuation::Valuation, jump::Assignment)::Valuation

The values after `jump`. The assignments are carried out one after the other, so that a
later one sees the new values of the earlier ones.
"""
function discrete_evolution(valuation::Valuation, jump::Assignment)::Valuation
    new_valuation::Valuation = copy(valuation)
    for (var, expr) in jump
        new_valuation[var] = evaluate(expr, new_valuation)
    end
    return new_valuation
end
