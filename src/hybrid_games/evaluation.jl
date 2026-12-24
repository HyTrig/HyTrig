"""
    evaluation.jl

Evaluation of expressions and constraints under a valuation, by walking the syntax tree.
`helper_functions.jl` compiles expressions and constraints that are evaluated often.

# Functions:
- `evaluate(expr::ExprLike, valuation::Valuation)::Real`: The value of an expression.
- `evaluate(constraint::Constraint, valuation::Valuation)::Bool`: The truth value of a constraint.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

export evaluate

# Check intermediate results as well, so min(1, 1/0) cannot hide an undefined operation.
@inline function _finite(value, expr)
    value isa AbstractFloat && !isfinite(value) &&
        throw(DomainError(value, "undefined arithmetic in $(expression_to_string(expr))"))
    return value
end

@inline _difference(left, right) = round4(left - right)

"""
    evaluate(expr::ExprLike, valuation::Valuation)::Real

The value of an expression. Every variable in it needs a value in `valuation`.
"""
function evaluate(expr::ExprLike, valuation::Valuation)::Real
    result = @match expr begin
        Const(value) => value
        Var(name) => valuation[name]
        Neg(expr1) => -1 * evaluate(expr1, valuation)
        Add(left, right) => evaluate(left, valuation) + evaluate(right, valuation)
        Mul(left, right) => evaluate(left, valuation) * evaluate(right, valuation)
        Sub(left, right) => evaluate(left, valuation) - evaluate(right, valuation)
        Div(left, right) => evaluate(left, valuation) / evaluate(right, valuation)
        Expon(base, power) => evaluate(base, valuation) ^ evaluate(power, valuation)
        Modulo(left, right) => evaluate(left, valuation) % evaluate(right, valuation)
        Abs(base) => abs(evaluate(base, valuation))
        Sin(base) => sin(evaluate(base, valuation))
        CoSin(base) => cos(evaluate(base, valuation))
        Tan(base) => tan(evaluate(base, valuation))
        CoTan(base) => cot(evaluate(base, valuation))
        Min(left, right) => min(evaluate(left, valuation), evaluate(right, valuation))
        Max(left, right) => max(evaluate(left, valuation), evaluate(right, valuation))
    end
    return _finite(result, expr)
end

"""
    evaluate(constraint::Constraint, valuation::Valuation)::Bool

Whether a constraint holds. Comparisons round the difference to four decimal places, so
that the numerical error of the flows does not decide them.
"""
function evaluate(constraint::Constraint, valuation::Valuation)::Bool
    @match constraint begin
        Truth(value) => value
        Less(left, right) => _difference(evaluate(left, valuation), evaluate(right, valuation)) < 0
        LeQ(left, right) => _difference(evaluate(left, valuation), evaluate(right, valuation)) <= 0
        Greater(left, right) => _difference(evaluate(left, valuation), evaluate(right, valuation)) > 0
        GeQ(left, right) => _difference(evaluate(left, valuation), evaluate(right, valuation)) >= 0
        Equal(left, right) => _difference(evaluate(left, valuation), evaluate(right, valuation)) == 0
        NotEqual(left, right) => _difference(evaluate(left, valuation), evaluate(right, valuation)) != 0
        And(left, right) => evaluate(left, valuation) && evaluate(right, valuation)
        Or(left, right) => evaluate(left, valuation) || evaluate(right, valuation)
        Not(c) => !evaluate(c, valuation)
        Imply(left, right) => !evaluate(left, valuation) || evaluate(right, valuation)
    end
end
