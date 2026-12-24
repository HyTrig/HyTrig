"""
    roots.jl

Formulas with a single variable. The real roots of all polynomials are separated by rational
points. The truth of the formula is constant between two neighboring roots, and at a root
exactly those polynomials vanish that change their sign there. So no algebraic number has to
be represented.

# Types:
- `Cells`: The signs of polynomials at all roots and between them.

# Functions:
- `satisfiable_line(logic, f, x)`: Whether some value of the only variable satisfies `f`.
- `solve_line(logic, f, x, domain)`: The simplest union of intervals that agrees with `f` on `domain`.
- `positive_threshold(logic, f, x)`: The first positive value at which `f` becomes true.

# Authors:
-
"""

"""
    Cells

`points[i]` lies between root `i-1` and root `i`. Column `2i-1` of `signs` belongs to `points[i]`
and column `2i` to root `i`.
"""
struct Cells
    points::Vector{Rat}
    index::Dict{Poly, Int}
    polynomials::Vector{Poly}
    signs::Matrix{Int8}
end

_sign_at(p::Poly, point::Rat)::Int = _signum(evaluate(p, point))

function _sturm_sequence(p::Poly, x::Int)::Vector{Poly}
    sequence = Poly[p, first(primitive(derivative(p, x)))]
    _leading_sign(derivative(p, x)) < 0 && (sequence[2] = -sequence[2])
    while !isconstant(sequence[end])
        a, b = sequence[end-1], sequence[end]
        rest, k = pseudo_remainder(a, b, x)
        iszero(rest) && break
        rest, sign = primitive(rest)
        isodd(k) && _leading_sign(b) < 0 && (sign = -sign)
        push!(sequence, sign > 0 ? -rest : rest)
    end
    return sequence
end

function _variations(sequence::Vector{Poly}, point::Rat)::Int
    count, last_sign = 0, 0
    for p in sequence
        sign = _sign_at(p, point)
        sign == 0 && continue
        count += last_sign == -sign
        last_sign = sign
    end
    return count
end

"A power of two that exceeds the absolute value of all roots of `p`."
function _root_bound(p::Poly)::Rat
    lead = BigInt(abs(p.coefficients[end].value))
    largest = maximum(c -> BigInt(abs(c.value)), p.coefficients)
    bound = big(2)
    while bound <= 1 + largest ÷ lead + 1
        bound *= 2
    end
    return Rat(ExactInt(bound))
end

const HALF = ExactInt(1) // ExactInt(2)

# A rational point between a and b that is not a root of p and has a small denominator
function _split_point(p::Poly, a::Rat, b::Rat)::Rat
    for i in 0:length(p.coefficients)
        n = ExactInt(2 + i)
        point = a + (b - a) * (div(n, ExactInt(2)) // n)
        iszero(evaluate(p, point)) || return point
    end
    # The points above are distinct except for the first ones, so this is not reached often
    point = (a + b) * HALF
    while iszero(evaluate(p, point))
        point = (a + point) * HALF
    end
    return point
end

"Rational points that separate all real roots of the square-free polynomial `p`."
function _separating_points(logic::Logic, p::Poly, x::Int)::Vector{Rat}
    isconstant(p) && return Rat[zero(Rat)]
    bound = _root_bound(p)
    sequence = _sturm_sequence(p, x)
    result = Rat[-bound]
    function split(a, b, variations_a, variations_b)
        checkpoint(logic)
        roots = variations_a - variations_b
        roots == 0 && return
        roots == 1 && return (push!(result, b); nothing)
        middle = _split_point(p, a, b)
        variations = _variations(sequence, middle)
        split(a, middle, variations_a, variations)
        split(middle, b, variations, variations_b)
    end
    split(-bound, bound, _variations(sequence, -bound), _variations(sequence, bound))
    return result
end

function _square_free(p::Poly, x::Int)::Poly
    isconstant(p) && return p
    g = common_divisor(p, derivative(p, x))
    return isconstant(g) ? p : first(primitive(exact_quotient(p, g)::Poly))
end

function _cells(logic::Logic, polynomials::Vector{Poly}, x::Int)::Cells
    free = Poly[_square_free(p, x) for p in polynomials]
    product = ONE_POLY
    for p in free
        product *= exact_quotient(p, common_divisor(product, p))::Poly
    end
    points = _separating_points(logic, product, x)
    signs = Matrix{Int8}(undef, length(polynomials), 2length(points) - 1)
    for (j, point) in enumerate(points), (i, p) in enumerate(polynomials)
        signs[i, 2j-1] = _sign_at(p, point)
        j == 1 && continue
        # A square-free polynomial changes its sign at every root
        changes = _sign_at(free[i], point) != _sign_at(free[i], points[j-1])
        signs[i, 2j-2] = changes ? 0 : signs[i, 2j-1]
    end
    return Cells(points, Dict(p => i for (i, p) in enumerate(polynomials)), free, signs)
end

function _holds(f::Formula, cells::Cells, column::Int)::Bool
    f.kind == CONSTANT && return istrue(f)
    f.kind == ATOM && return !iszero(f.signs & _signs(Int(cells.signs[cells.index[f.polynomial], column])))
    return f.kind == CONJUNCTION ? all(g -> _holds(g, cells, column), f.parts) : any(g -> _holds(g, cells, column), f.parts)
end

function satisfiable_line(logic::Logic, f::Formula, x::Int)::Bool
    f.kind == CONSTANT && return istrue(f)
    cells = _cells(logic, unique!(Poly[a.polynomial for a in _atoms(f)]), x)
    return any(column -> _holds(f, cells, column), axes(cells.signs, 2))
end

"""
The value of root `i`, or `nothing` if it is irrational, together with the row of a square-free
polynomial of least degree that vanishes there.
"""
function _root(cells::Cells, i::Int, x::Int)::Tuple{Union{Rat, Nothing}, Int}
    row = argmin(j -> iszero(cells.signs[j, 2i]) ? degree(cells.polynomials[j], x) : typemax(Int),
                 eachindex(cells.polynomials))
    p = cells.polynomials[row]
    degree(p, x) == 1 && return -p.coefficients[1].value // p.coefficients[2].value, row
    # A rational root of a polynomial with integer coefficients is a multiple of 1/lead
    lead = abs(p.coefficients[end].value)
    a, b = cells.points[i], cells.points[i+1]
    sign = _sign_at(p, a)
    while (b - a) * lead >= 1
        middle = (a + b) * HALF
        value = _sign_at(p, middle)
        value == 0 && return middle, row
        value == sign ? (a = middle) : (b = middle)
    end
    candidate = fld(numerator(b) * lead, denominator(b)) // lead
    return a < candidate && iszero(evaluate(p, candidate)) ? candidate : nothing, row
end

# The set of values above (side = 1) or below (side = -1) root i, with the root itself if closed
function _half_line(logic::Logic, cells::Cells, i::Int, side::Int, closed::Bool, x::Int)::Formula
    signs = (side > 0 ? POSITIVE : NEGATIVE) | (closed ? ZERO : 0x00)
    root, row = _root(cells, i, x)
    p = cells.polynomials[row]
    linear(q::Rat) = scale(variable(x), denominator(q)) - constant(numerator(q))
    root === nothing || return atom(logic, linear(root), signs)
    near, far = side > 0 ? (cells.points[i], cells.points[i+1]) : (cells.points[i+1], cells.points[i])
    value = _signs(Int(cells.signs[row, side > 0 ? 2i + 1 : 2i - 1])) | (closed ? ZERO : 0x00)
    inside = conjunction(logic, atom(logic, linear(near), side > 0 ? POSITIVE : NEGATIVE), atom(logic, p, value))
    others = side > 0 ? (i+1:length(cells.points)-1) : (1:i-1)
    all(j -> !iszero(cells.signs[row, 2j]), others) && return inside
    return disjunction(logic, atom(logic, linear(far), side > 0 ? NONNEGATIVE : NONPOSITIVE), inside)
end

"""
    solve_line(logic::Logic, f::Formula, x::Int, domain::Formula=truth(logic, true))::Formula

A union of intervals that agrees with `f` wherever `domain` holds, with as few boundaries as
possible. Both formulas have no other variable than `x`.
"""
function solve_line(logic::Logic, f::Formula, x::Int, domain::Formula=truth(logic, true))::Formula
    f.kind == CONSTANT && return f
    cells = _cells(logic, unique!(Poly[a.polynomial for a in [_atoms(f); _atoms(domain)]]), x)
    columns = axes(cells.signs, 2)
    relevant = [_holds(domain, cells, column) for column in columns]
    any(relevant) || return truth(logic, false)
    value = _holds(f, cells, findfirst(relevant))
    intervals = Formula[]
    start = value ? truth(logic, true) : nothing
    for column in columns
        relevant[column] || continue
        _holds(f, cells, column) == value && continue
        value = !value
        # The value changes at the root of this column or just before this open interval
        i, at_root = fld(column, 2), iseven(column)
        if value
            start = _half_line(logic, cells, i, 1, at_root, x)
        else
            push!(intervals, conjunction(logic, start, _half_line(logic, cells, i, -1, !at_root, x)))
            start = nothing
        end
    end
    start === nothing || push!(intervals, start)
    return disjunction(logic, intervals)
end

"""
    positive_threshold(logic::Logic, f::Formula, x::Int)::Union{Rat, Nothing}

For a set `f` of values of `x` that is closed upwards, a positive rational number outside of
`f`, as large as possible up to a rational approximation of an irrational bound. Returns `nothing`
if `f` contains arbitrarily small positive numbers, and 0 if it contains no positive number.
"""
function positive_threshold(logic::Logic, f::Formula, x::Int)::Union{Rat, Nothing}
    f.kind == CONSTANT && return istrue(f) ? nothing : zero(Rat)
    cells = _cells(logic, unique!(Poly[variable(x); Poly[a.polynomial for a in _atoms(f)]]), x)
    origin = findfirst(c -> iseven(c) && iszero(cells.signs[1, c]), axes(cells.signs, 2))::Int
    for column in origin+1:size(cells.signs, 2)
        _holds(f, cells, column) || continue
        column == origin + 1 && return nothing
        # Below the first root of f, or below an irrational bound
        iseven(column) && return cells.points[column ÷ 2]
        i = (column - 1) ÷ 2
        root, _ = _root(cells, i, x)
        return something(root, cells.points[i])
    end
    return zero(Rat)
end

"""
    bound_interval(logic::Logic, f::Formula, x::Int)

For `f` as in `positive_threshold` with a positive least upper bound θ of its complement,
a function that maps `n` to rational numbers `(low, high)` with `low < θ <= high`, `high - low`
at most `2^-n` times the initial width and `low` outside of `f`.
"""
function bound_interval(logic::Logic, f::Formula, x::Int)
    low = positive_threshold(logic, f, x)
    cells = _cells(logic, unique!(Poly[variable(x); Poly[a.polynomial for a in _atoms(f)]]), x)
    i = findfirst(>(low), cells.points)
    i === nothing && return n -> (low, low)
    high = cells.points[i]
    return function (n)
        a, b = low, high
        for _ in 1:n
            middle = (a + b) * HALF
            _holds_at(logic, f, x, middle) ? (b = middle) : (a = middle)
        end
        return a, b
    end
end

"Whether `f` holds if its only variable `x` has the value `point`."
_holds_at(logic::Logic, f::Formula, x::Int, point::Rat)::Bool = _holds_point(f, x, point)

function _holds_point(f::Formula, x::Int, point::Rat)::Bool
    f.kind == CONSTANT && return istrue(f)
    f.kind == ATOM && return !iszero(f.signs & _signs(_signum(evaluate(f.polynomial, point))))
    return f.kind == CONJUNCTION ? all(g -> _holds_point(g, x, point), f.parts) : any(g -> _holds_point(g, x, point), f.parts)
end

"The value of a polynomial at a rational point."
function evaluate(p::Poly, values::AbstractDict{Int, Rat})::Rat
    p.variable == 0 && return Rat(p.value)
    x = values[p.variable]
    result = zero(Rat)
    for c in Iterators.reverse(p.coefficients)
        result = result * x + evaluate(c, values)
    end
    return result
end

"""
    specialize(logic::Logic, f::Formula, values::AbstractDict{Int, Rat})::Formula

`f` with the variables in `values` replaced by rational numbers.
"""
function specialize(logic::Logic, f::Formula, values::AbstractDict{Int, Rat})::Formula
    touched = reduce(|, (_bit(x) for x in keys(values)); init=Variables(0))
    return _map_atoms(logic, f, touched) do a
        p = a.polynomial
        rest = _variables(p.variables & ~touched)
        isempty(rest) && return truth(logic, !iszero(a.signs & _signs(_signum(evaluate(p, values)))))
        # Rational coefficients, scaled by a positive common denominator
        terms = Tuple{Vector{Pair{Int, Int}}, Rat}[]
        _each_term(p) do monomial, c
            value = Rat(c)
            kept = Pair{Int, Int}[]
            for (x, n) in monomial
                haskey(values, x) ? (value *= values[x]^n) : push!(kept, x => n)
            end
            push!(terms, (kept, value))
        end
        scale_by = reduce(lcm, (denominator(v) for (_, v) in terms); init=ExactInt(1))
        q = ZERO_POLY
        for (monomial, v) in terms
            term = constant(numerator(v) * div(scale_by, denominator(v)))
            for (x, n) in monomial
                term *= variable(x)^n
            end
            q += term
        end
        atom(logic, q, a.signs)
    end
end
