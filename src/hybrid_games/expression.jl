"""
    expression.jl

Arithmetic expressions over the variables of a game, as syntax trees.

# Types:
- `ExprLike`: Abstract type of all expressions.
- `Const`, `Var`: Numbers and variables.
- `Neg`, `Add`, `Mul`, `Sub`, `Div`, `Expon`, `Modulo`: Arithmetic operators.
- `Abs`, `Sin`, `CoSin`, `Tan`, `CoTan`, `Min`, `Max`: Functions.

# Constants:
- `Variable`: Type of variable names.

# Functions:
- `expression_to_string(expr::ExprLike)::String`: Pretty-print an expression.
- `get_all_variables(expr::ExprLike)::Set{Variable}`: The variables of an expression.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

export Variable
export ExprLike, Const, Var, Neg, Add, Mul, Sub, Div, Expon, Modulo, Abs, Sin, CoSin, Tan, CoTan, Min, Max
export expression_to_string, get_all_variables

"The name of a variable."
const Variable = Symbol

"Abstract type of all arithmetic expressions."
abstract type ExprLike end

"""
    Const(value::Real)

A numeric constant. Rational values stay exact, as required by PHG. All other
values are stored as `Float64`, as used by HGT.
"""
struct Const <: ExprLike
    value::Union{Float64, Rational{BigInt}}

    Const(value::Rational) = new(Rational{BigInt}(value))
    Const(value::Real) = new(Float64(value))
end

# The parser does not read exponents such as in `1.0e6`.
function _constant_to_string(value::Float64)::String
    text = string(value)
    parts = match(r"^(-?)(\d)\.(\d+)e(-?\d+)$", text)
    isnothing(parts) && return text
    sign, first, rest, exponent = parts
    shift = Base.parse(Int, exponent)
    shift < 0 && return "$(sign)0.$("0"^(-shift - 1))$first$rest"
    digits = rpad(rest, shift + 1, '0')
    return "$sign$first$(digits[1:shift]).$(digits[(shift + 1):end])"
end

_constant_to_string(value::Rational) = isone(denominator(value)) ? string(numerator(value)) : "$(numerator(value))/$(denominator(value))"

"A variable."
struct Var <: ExprLike
    name::Variable
end

"The negation `-expr`."
struct Neg <: ExprLike
    expr::ExprLike
end

"The sum `left + right`."
struct Add <: ExprLike
    left::ExprLike
    right::ExprLike
end

"The product `left * right`."
struct Mul <: ExprLike
    left::ExprLike
    right::ExprLike
end

"The difference `left - right`."
struct Sub <: ExprLike
    left::ExprLike
    right::ExprLike
end

"The quotient `left / right`."
struct Div <: ExprLike
    left::ExprLike
    right::ExprLike
end

"The power `base ^ power`."
struct Expon <: ExprLike
    base::ExprLike
    power::ExprLike
end

"The remainder `left % right`. It has the sign of `left`."
struct Modulo <: ExprLike
    left::ExprLike
    right::ExprLike
end

"The absolute value `abs(expr)`."
struct Abs <: ExprLike
    expr::ExprLike
end

"The sine `sin(base)`, in radians."
struct Sin <: ExprLike
    base::ExprLike
end

"The cosine `cos(base)`, in radians."
struct CoSin <: ExprLike
    base::ExprLike
end

"The tangent `tan(base)`, in radians."
struct Tan <: ExprLike
    base::ExprLike
end

"The cotangent `cot(base)`, in radians."
struct CoTan <: ExprLike
    base::ExprLike
end

"The minimum `min(left, right)`."
struct Min <: ExprLike
    left::ExprLike
    right::ExprLike
end

"The maximum `max(left, right)`."
struct Max <: ExprLike
    left::ExprLike
    right::ExprLike
end

# A sign or a fraction in front of `^` needs parentheses, because `-x ^ 2` is `-(x ^ 2)`.
function _base_to_string(base::ExprLike)::String
    text = expression_to_string(base)
    signed = base isa Neg || (base isa Const && (base.value < 0 || occursin('/', text)))
    return signed ? "($text)" : text
end

"""
    expression_to_string(expr::ExprLike)::String

Pretty-print an expression in the syntax that the parser reads.
"""
function expression_to_string(expr::ExprLike)::String
    @match expr begin
        Const(value) => _constant_to_string(value)
        Var(name) => String(name)
        Neg(expr1) => "-$(expression_to_string(expr1))"
        Add(left, right) => "($(expression_to_string(left)) + $(expression_to_string(right)))"
        Mul(left, right) => "($(expression_to_string(left)) * $(expression_to_string(right)))"
        Sub(left, right) => "($(expression_to_string(left)) - $(expression_to_string(right)))"
        Div(left, right) => "($(expression_to_string(left)) / $(expression_to_string(right)))"
        Expon(base, power) => "($(_base_to_string(base)) ^ $(expression_to_string(power)))"
        Modulo(left, right) => "($(expression_to_string(left)) % $(expression_to_string(right)))"
        Abs(expr) => "abs($(expression_to_string(expr)))"
        Sin(base) => "sin($(expression_to_string(base)))"
        CoSin(base) => "cos($(expression_to_string(base)))"
        Tan(base) => "tan($(expression_to_string(base)))"
        CoTan(base) => "cot($(expression_to_string(base)))"
        Min(left, right) => "min($(expression_to_string(left)), $(expression_to_string(right)))"
        Max(left, right) => "max($(expression_to_string(left)), $(expression_to_string(right)))"
    end
end

"""
    get_all_variables(expr::ExprLike)::Set{Variable}

The variables that occur in an expression.
"""
function get_all_variables(expr::ExprLike)::Set{Variable}
    @match expr begin
        Const(_) => Set{Variable}()
        Var(name) => Set{Variable}([name])
        _ => mapreduce(field -> get_all_variables(getfield(expr, field)), union, fieldnames(typeof(expr)))
    end
end
