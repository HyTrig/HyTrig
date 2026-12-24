"""
    Polynomial Parser

Parser for the polynomial fragment of hybrid ATL used by PHG. It produces the same
`Constraint`, `State_Formula` and `Strategy_Formula` types as `parse`. It keeps all
constants exact and rejects everything that is not a polynomial.

# Functions:
- `parse_polynomial(str, bindings, level)`: Convert a string into a polynomial logic formula.
- `parse_rational(str)::Rational{BigInt}`: Convert a decimal, scientific or fractional literal exactly.

# Authors:
-
"""

export parse_rational

const DECIMAL = r"^(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$"

"""
Largest absolute value of a decimal exponent and largest degree of a power. Numbers are exact, so
`1e999999999` would need gigabytes of memory.
"""
const MAX_EXPONENT = 1000

# The exponent in `text`, which must have at most `MAX_EXPONENT` as absolute value
function _parse_exponent(text::AbstractString)::Int
    exponent = tryparse(Int, text)
    if isnothing(exponent) || !(-MAX_EXPONENT <= exponent <= MAX_EXPONENT)
        throw(ParseError("The exponent $text is too large. At most $MAX_EXPONENT is supported."))
    end
    return exponent
end

function _parse_decimal(str::AbstractString)::Rational{BigInt}
    m = match(DECIMAL, str)
    isnothing(m) && throw(ParseError("'$str' is an invalid number."))
    fraction = something(m[2], "")
    exponent = _parse_exponent(something(m[3], "0")) - length(fraction)
    return Base.parse(BigInt, m[1] * fraction) * (big(10) // 1)^exponent
end

"""
    parse_rational(str::AbstractString)::Rational{BigInt}

Convert a literal such as `-0.25`, `1e-3` or `3/7` without rounding.
"""
function parse_rational(str::AbstractString)::Rational{BigInt}
    parts = strip.(split(strip(str), '/'))
    length(parts) <= 2 || throw(ParseError("'$str' is an invalid number."))
    number = _parse_decimal(replace(parts[1], r"^[+-]" => ""))
    startswith(parts[1], "-") && (number = -number)
    length(parts) == 1 && return number
    denominator = _parse_decimal(parts[2])
    iszero(denominator) && throw(ParseError("'$str' divides by zero."))
    return number / denominator
end

const POLYNOMIAL_TOKENS = r"\d+(?:\.\d+)?(?:[eE][+-]?\d+)?|[A-Za-z][A-Za-z0-9_]*'?|<=|>=|==|!=|&&|\|\||->|\S"

# Binding strength of the binary operators
const POLYNOMIAL_STRENGTH = Dict(
    "->" => 1, "||" => 2, "&&" => 3,
    "<" => 4, "<=" => 4, ">" => 4, ">=" => 4, "==" => 4, "!=" => 4,
    "+" => 5, "-" => 5, "*" => 6, "/" => 6, "^" => 8
)
const NEGATION_STRENGTH = 4
const SIGN_STRENGTH = 7

const POLYNOMIAL_OPERATORS = Dict(
    "<" => Less, "<=" => LeQ, ">" => Greater, ">=" => GeQ, "==" => Equal, "!=" => NotEqual,
    "+" => Add, "-" => Sub, "*" => Mul
)
const CONSTRAINT_CONNECTIVES = Dict("&&" => And, "||" => Or, "->" => Imply)
const STATE_CONNECTIVES = Dict("&&" => State_And, "||" => State_Or, "->" => State_Imply)

const Polynomial_Formula = Union{State_Formula, Constraint, ExprLike}

_to_state(formula::Constraint) = State_Constraint(formula)
_to_state(formula::State_Formula) = formula

mutable struct Polynomial_Tokens
    text::String
    tokens::Vector{String}
    position::Int
    bindings::Bindings
    level::ParseLevel
end

_peek(t::Polynomial_Tokens) = get(t.tokens, t.position, "")
_next!(t::Polynomial_Tokens) = (token = _peek(t); t.position += 1; token)
_fail(t::Polynomial_Tokens, reason) = throw(ParseError("$reason in '$(t.text)'."))
_expect(t, formula, type, name) = formula isa type ? formula : _fail(t, "Expected $name")

function _parse_operand!(t::Polynomial_Tokens)::Polynomial_Formula
    token = _next!(t)
    if token == "("
        formula = _parse_operators!(t, 1)
        _next!(t) == ")" || _fail(t, "Missing ')'")
        return formula
    elseif token == "-"
        return Neg(_expect(t, _parse_operators!(t, SIGN_STRENGTH), ExprLike, "a polynomial after '-'"))
    elseif token == "+"
        return _expect(t, _parse_operators!(t, SIGN_STRENGTH), ExprLike, "a polynomial after '+'")
    elseif token == "!"
        formula = _expect(t, _parse_operators!(t, NEGATION_STRENGTH), Union{Constraint, State_Formula}, "a constraint after '!'")
        return formula isa Constraint ? Not(formula) : State_Not(formula)
    elseif token in ("true", "false")
        return Truth(token == "true")
    elseif token in t.bindings.variables
        return Var(Symbol(token))
    elseif t.level == state && token in ("deadlock", "Deadlock")
        return State_Deadlock()
    elseif t.level == state && token in t.bindings.locations
        return State_Location(Symbol(token))
    elseif occursin(DECIMAL, token)
        return Const(_parse_decimal(token))
    end
    _fail(t, isempty(token) ? "Unexpected end" : "Unknown or unexpected '$token'")
end

function _parse_operators!(t::Polynomial_Tokens, strength::Int)::Polynomial_Formula
    left = _parse_operand!(t)
    while get(POLYNOMIAL_STRENGTH, _peek(t), 0) >= strength
        operator = _next!(t)
        if operator == "^"
            _expect(t, left, ExprLike, "a polynomial before '^'")
            exponent = _next!(t)
            occursin(r"^\d+$", exponent) || _fail(t, "Exponents must be nonnegative integers")
            left = Expon(left, Const(_parse_exponent(exponent) // 1))
            continue
        end
        # Implication associates to the right, all other operators to the left
        own = POLYNOMIAL_STRENGTH[operator]
        right = _parse_operators!(t, operator == "->" ? own : own + 1)
        if haskey(CONSTRAINT_CONNECTIVES, operator)
            (left isa ExprLike || right isa ExprLike) && _fail(t, "Expected constraints around '$operator'")
            left = left isa Constraint && right isa Constraint ?
                CONSTRAINT_CONNECTIVES[operator](left, right) :
                STATE_CONNECTIVES[operator](_to_state(left), _to_state(right))
            continue
        end
        (left isa ExprLike && right isa ExprLike) || _fail(t, "Expected polynomials around '$operator'")
        if operator == "/"
            right isa Const && !iszero(right.value) || _fail(t, "Only division by a nonzero number is allowed")
            left = Div(left, right)
        else
            left = POLYNOMIAL_OPERATORS[operator](left, right)
        end
    end
    return left
end

function _parse_strategy(str::String, bindings::Bindings)::Strategy_Formula
    isempty(strip(str)) && throw(ParseError("Cannot parse an empty query."))
    m = match(r"^\s*(<<|\[\[)([^<>\[\]]*)(>>|\]\])\s*([FG])\b(.*)$"s, str)
    isnothing(m) && return Strategy_to_State(parse_polynomial(str, bindings, state))
    exists = m[1] == "<<"
    exists == (m[3] == ">>") || throw(ParseError("Mismatched coalition brackets in '$str'."))
    names = isempty(strip(m[2])) ? SubString{String}[] : split(strip(m[2]), r"\s*,\s*|\s+")
    for name in names
        name in bindings.agents || throw(ParseError("Unknown agent '$name' in '$str'."))
    end
    allunique(names) || throw(ParseError("Repeated agent in '$str'."))
    isempty(strip(m[5])) && throw(ParseError("Missing state formula in '$str'."))
    formula = parse_polynomial(String(m[5]), bindings, state)
    quantifier = exists ? (m[4] == "F" ? Exist_Eventually : Exist_Always) :
                          (m[4] == "F" ? All_Eventually : All_Always)
    return quantifier(Agent[Agent(name) for name in names], formula)
end

"""
    parse_polynomial(str::String, bindings::Bindings, level::ParseLevel)

Convert `str` into a logic formula over polynomials. As for `parse`, an empty
constraint means true and an empty state formula means false.

# Examples
```julia-repl
julia> parse_polynomial("x^2 <= 1/3", Bindings([], [], ["x"]), constraint)
LeQ(Expon(Var(:x), Const(2)), Div(Const(1), Const(3)))
```
"""
function parse_polynomial(str::AbstractString, bindings::Bindings, level::ParseLevel)::Union{Strategy_Formula, Polynomial_Formula}
    level == strategy && return _parse_strategy(String(str), bindings)
    if isempty(strip(str))
        level == constraint && return Truth(true)
        level == state && return State_Constraint(Truth(false))
        throw(ParseError("Cannot parse empty expressions."))
    end
    t = Polynomial_Tokens(str, [m.match for m in eachmatch(POLYNOMIAL_TOKENS, str)], 1, bindings, level)
    formula = _parse_operators!(t, 1)
    isempty(_peek(t)) || _fail(t, "Unexpected '$(_peek(t))'")
    level == expression && return _expect(t, formula, ExprLike, "a polynomial")
    formula isa ExprLike && _fail(t, "Expected a constraint, not a polynomial,")
    return level == state ? _to_state(formula) : formula
end
