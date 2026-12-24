"""
    compile.jl

Translation of PHG constraints and state formulas into exact real-arithmetic formulas.
Variable `i` stands for the `i`-th variable of the game and `d + i` for its primed name, so
that each constraint is translated once and then instantiated by substitution.

# Types:
- `Game_Data`: The game with all constraints translated.

# Functions:
- `polynomial(expr, index)`: An expression as polynomial with a positive denominator.
- `compile(logic, constraint, index)`: A constraint as formula.

# Authors:
-
"""

"A polynomial with rational coefficients, as an integer polynomial and a positive denominator."
struct Rational_Polynomial
    numerator::RA.Poly
    denominator::RA.ExactInt
end

_rational(numerator::RA.Poly) = Rational_Polynomial(numerator, RA.ExactInt(1))

function _rational(q::Rational)
    r = Rational{BigInt}(q)
    return Rational_Polynomial(RA.constant(numerator(r)), RA.ExactInt(denominator(r)))
end

function Base.:+(p::Rational_Polynomial, q::Rational_Polynomial)
    return Rational_Polynomial(RA.scale(p.numerator, q.denominator) + RA.scale(q.numerator, p.denominator),
                               p.denominator * q.denominator)
end
Base.:-(p::Rational_Polynomial) = Rational_Polynomial(-p.numerator, p.denominator)
Base.:-(p::Rational_Polynomial, q::Rational_Polynomial) = p + (-q)
Base.:*(p::Rational_Polynomial, q::Rational_Polynomial) =
    Rational_Polynomial(p.numerator * q.numerator, p.denominator * q.denominator)

"Largest number of binary digits of a constant, e.g. in `(10^1000)^1000`."
const MAX_DIGITS = 10^6

_digits(p::RA.Poly) = RA.isconstant(p) ? ndigits(BigInt(RA.constant_value(p)); base=2) : maximum(_digits, p.coefficients)

function _power(p::Rational_Polynomial, n::Integer)
    n >= 0 || throw(ArgumentError("negative exponent"))
    n * max(_digits(p.numerator), ndigits(BigInt(p.denominator); base=2)) <= MAX_DIGITS + n ||
        throw(RA.Exhausted("a constant has more than $MAX_DIGITS binary digits"))
    return Rational_Polynomial(p.numerator^n, p.denominator^n)
end

"""
    polynomial(expr::ExprLike, index::Dict{Symbol, Int})::Rational_Polynomial

The polynomial of a PHG expression. Constants must be exact rationals.
"""
function polynomial(expr::ExprLike, index::Dict{Symbol, Int})::Rational_Polynomial
    @match expr begin
        Const(value) => value isa Rational ? _rational(value) :
            throw(ArgumentError("the constant $value is not exact"))
        Var(name) => _rational(RA.variable(index[name]))
        Neg(e) => -polynomial(e, index)
        Add(left, right) => polynomial(left, index) + polynomial(right, index)
        Sub(left, right) => polynomial(left, index) - polynomial(right, index)
        Mul(left, right) => polynomial(left, index) * polynomial(right, index)
        Div(left, Const(value)) && if value isa Rational && !iszero(value) end =>
            polynomial(left, index) * _rational(inv(Rational{BigInt}(value)))
        Expon(base, Const(value)) && if value isa Rational && isinteger(value) && value >= 0 end =>
            _power(polynomial(base, index), Integer(value))
        _ => throw(ArgumentError("$(expression_to_string(expr)) is not a polynomial"))
    end
end

"The formula `left relation right`. The denominators are positive, so they do not change signs."
function _comparison(logic::RA.Logic, left::ExprLike, right::ExprLike, relation::Symbol, index)
    difference = polynomial(left, index) - polynomial(right, index)
    return RA.compare(logic, difference.numerator, relation)
end

"""
    compile(logic::RA.Logic, constraint::Constraint, index::Dict{Symbol, Int})::RA.Formula

The formula of a Boolean combination of polynomial comparisons.
"""
function compile(logic::RA.Logic, constraint::Constraint, index::Dict{Symbol, Int})::RA.Formula
    @match constraint begin
        Truth(value) => RA.truth(logic, value)
        Less(left, right) => _comparison(logic, left, right, :<, index)
        LeQ(left, right) => _comparison(logic, left, right, :<=, index)
        Greater(left, right) => _comparison(logic, left, right, :>, index)
        GeQ(left, right) => _comparison(logic, left, right, :>=, index)
        Equal(left, right) => _comparison(logic, left, right, :(==), index)
        NotEqual(left, right) => _comparison(logic, left, right, :!=, index)
        And(left, right) => RA.conjunction(logic, compile(logic, left, index), compile(logic, right, index))
        Or(left, right) => RA.disjunction(logic, compile(logic, left, index), compile(logic, right, index))
        Not(c) => RA.negation(logic, compile(logic, c, index))
        Imply(left, right) => RA.disjunction(logic, RA.negation(logic, compile(logic, left, index)), compile(logic, right, index))
    end
end

"""
    Game_Data

The translated game. Formulas use the variables `1:d` for the values of the game variables
and `d+1:2d` for the values after a jump.

# Fields
- `outcomes[e]`: The jump relation of edge `e`, with the guard, the target invariant and
  the unchanged variables (`EdgeOutcome` in Lean).
- `owner[e]`: The agent of edge `e`.
- `leaving[i]`: The edges that leave location `i`.
"""
struct Game_Data
    game::PHG_Game
    d::Int
    names::Dict{Symbol, Int}
    location_index::Dict{Symbol, Int}
    invariants::Vector{RA.Formula}
    rates::Vector{RA.Formula}
    outcomes::Vector{RA.Formula}
    owner::Vector{Agent}
    decision::Vector{Decision}
    source::Vector{Int}
    target::Vector{Int}
    leaving::Vector{Vector{Int}}
    entering::Vector{Vector{Int}}
    initial::Int
    initial_valuation::RA.Formula
end

"""
    written_variables(jump::Constraint, variables)

The variables whose primed name occurs in `jump`. All others keep their value.
"""
function written_variables(jump::Constraint, variables)
    names = Set{Variable}()
    for atom in get_atomic_constraints(jump)
        atom isa Truth || union!(names, get_all_variables(atom.left), get_all_variables(atom.right))
    end
    return filter(variable -> primed(variable) in names, variables)
end

_variable_poly(i::Int) = RA.variable(i)

"Whether the polynomial has total degree at most one."
function _affine(p::RA.Poly)::Bool
    while !RA.isconstant(p)
        length(p.coefficients) <= 2 || return false
        length(p.coefficients) == 2 && !RA.isconstant(p.coefficients[2]) && return false
        p = p.coefficients[1]
    end
    return true
end

function Game_Data(logic::RA.Logic, game::PHG_Game)
    variables = collect(keys(game.initial_valuation))
    d = length(variables)
    names = Dict(v => i for (i, v) in enumerate(variables))
    jump_names = merge(names, Dict(primed(v) => d + i for (i, v) in enumerate(variables)))
    location_index = Dict(location.name => i for (i, location) in enumerate(game.locations))
    invariants = [compile(logic, location.invariant, names) for location in game.locations]
    rates = [compile(logic, location.flow, names) for location in game.locations]
    after = Dict(i => _variable_poly(d + i) for i in 1:d)
    outcomes = map(game.edges) do edge
        target = location_index[edge.target_location.name]
        kept = setdiff(variables, written_variables(edge.jump, variables))
        RA.conjunction(logic, RA.Formula[
            compile(logic, edge.guard, names);
            [RA.compare(logic, _variable_poly(d + names[v]) - _variable_poly(names[v]), :(==)) for v in kept];
            RA.substitute(logic, invariants[target], after);
            compile(logic, edge.jump, jump_names)])
    end
    source = [location_index[edge.start_location.name] for edge in game.edges]
    target = [location_index[edge.target_location.name] for edge in game.edges]
    leaving = [Int[] for _ in game.locations]
    entering = [Int[] for _ in game.locations]
    for e in eachindex(source)
        push!(leaving[source[e]], e)
        push!(entering[target[e]], e)
    end
    initial_valuation = RA.conjunction(logic, RA.Formula[compile(logic, c, names) for c in values(game.initial_valuation)])
    return Game_Data(game, d, names, location_index, invariants, rates, outcomes,
                     [first(edge.decision) for edge in game.edges], [edge.decision for edge in game.edges],
                     source, target, leaving, entering,
                     location_index[game.initial_location.name], initial_valuation)
end
