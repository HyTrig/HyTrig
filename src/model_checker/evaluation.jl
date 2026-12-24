"""
    evaluation.jl

Evaluation of state formulas in a configuration of a Hybrid Game with Triggers.

# Functions:
- `evaluate_state(formula, config, deadlock)::Bool`: The truth value of a state formula.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

export evaluate_state

"""
    evaluate_state(formula::State_Formula, config::Configuration, deadlock::Bool)::Bool

Whether a state formula holds in `config`. `deadlock` tells whether the play is stuck
there.
"""
function evaluate_state(formula::State_Formula, config::Configuration, deadlock::Bool)::Bool
    @match formula begin
        State_Location(loc) => loc == config.location.name
        State_Constraint(constraint) => evaluate(constraint, config.valuation)
        State_And(left, right) => evaluate_state(left, config, deadlock) && evaluate_state(right, config, deadlock)
        State_Or(left, right) => evaluate_state(left, config, deadlock) || evaluate_state(right, config, deadlock)
        State_Not(f) => ! evaluate_state(f, config, deadlock)
        State_Imply(left, right) => ! evaluate_state(left, config, deadlock) || evaluate_state(right, config, deadlock)
        State_Deadlock() => deadlock
    end
end
