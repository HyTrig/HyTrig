"""
    simplification.jl

Simplification of formulas under assumptions. The assumptions are kept as intervals: every
atom bounds a polynomial without constant term, e.g. `2x + 4y - 3 < 0` states that `x + 2y`
is below 3/2. Interval arithmetic then determines the signs of many other polynomials.

# Types:
- `Range`: An interval with open, closed or infinite ends.
- `Knowledge`: The current assumptions.

# Functions:
- `known_signs(logic, knowledge, p)`: The signs that `p` can have under the assumptions.
- `assume!(logic, knowledge, a)`: Add an atom and report whether a contradiction was found.
- `assuming(logic, f)`: The atoms that are implied by a formula, as assumptions.
- `simplify(logic, f, knowledge)`: A formula that is equivalent under the assumptions.

# Authors:
-
"""

"""
    Range

An interval. An end of kind `:none` is infinite, the others are `:open` or `:closed`.
"""
struct Range
    low::Rat
    low_kind::Symbol
    high::Rat
    high_kind::Symbol
end

const EVERYTHING = Range(zero(Rat), :none, zero(Rat), :none)
_point(x::Rat) = Range(x, :closed, x, :closed)

"The signs of `x - t` for all `x` in the interval."
function _signs(range::Range, t::Rat)::Signs
    signs = ANY_SIGN
    if range.low_kind != :none
        range.low >= t && (signs &= ~NEGATIVE)
        (range.low > t || range.low == t && range.low_kind == :open) && (signs &= ~ZERO)
    end
    if range.high_kind != :none
        range.high <= t && (signs &= ~POSITIVE)
        (range.high < t || range.high == t && range.high_kind == :open) && (signs &= ~ZERO)
    end
    return signs
end

function _intersect(a::Range, b::Range)::Range
    use_b_low = b.low_kind != :none && (a.low_kind == :none || b.low > a.low || b.low == a.low && b.low_kind == :open)
    use_b_high = b.high_kind != :none && (a.high_kind == :none || b.high < a.high || b.high == a.high && b.high_kind == :open)
    return Range(use_b_low ? b.low : a.low, use_b_low ? b.low_kind : a.low_kind,
                 use_b_high ? b.high : a.high, use_b_high ? b.high_kind : a.high_kind)
end

_isempty(r::Range) = r.low_kind != :none && r.high_kind != :none &&
    (r.low > r.high || r.low == r.high && !(r.low_kind == r.high_kind == :closed))

_add_kind(a::Symbol, b::Symbol) = a == :none || b == :none ? :none : a == b == :closed ? :closed : :open

_plus(a::Range, b::Range) = Range(a.low + b.low, _add_kind(a.low_kind, b.low_kind),
                                  a.high + b.high, _add_kind(a.high_kind, b.high_kind))

function _times(a::Range, b::Range)::Range
    low = high = zero(Rat)
    low_kind = high_kind = :unset
    for (x, x_kind, x_side) in ((a.low, a.low_kind, -1), (a.high, a.high_kind, 1)),
        (y, y_kind, y_side) in ((b.low, b.low_kind, -1), (b.high, b.high_kind, 1))

        # An infinite end times zero is zero
        sign_x = x_kind == :none ? x_side : _signum(x)
        sign_y = y_kind == :none ? y_side : _signum(y)
        sign = sign_x * sign_y
        if sign != 0 && (x_kind == :none || y_kind == :none)
            sign < 0 ? (low_kind = :none) : (high_kind = :none)
            continue
        end
        value = sign == 0 ? zero(Rat) : x * y
        attained = x_kind == y_kind == :closed || sign_x == 0 && x_kind == :closed || sign_y == 0 && y_kind == :closed
        kind = attained ? :closed : :open
        if low_kind == :unset || low_kind != :none && (value < low || value == low && kind == :closed)
            low, low_kind = value, kind
        end
        if high_kind == :unset || high_kind != :none && (value > high || value == high && kind == :closed)
            high, high_kind = value, kind
        end
    end
    return Range(low, low_kind, high, high_kind)
end

function _power(a::Range, n::Int)::Range
    result = a
    for _ in 2:n
        result = _times(result, a)
    end
    return iseven(n) ? _intersect(result, Range(zero(Rat), :closed, zero(Rat), :none)) : result
end

"""
    Knowledge()

Assumptions, as intervals of polynomials without constant term and as signs of polynomials.
`facts` are the assumed atoms. All changes are recorded, so that they can be undone.
"""
struct Knowledge
    ranges::Dict{Poly, Range}
    signs::Dict{Poly, Signs}
    facts::Vector{Formula}
    changes::Vector{Tuple{Formula, Poly, Union{Range, Nothing}, Union{Signs, Nothing}}}
end

Knowledge() = Knowledge(Dict(), Dict(), Formula[], [])

_constant_term(p::Poly)::ExactInt = (while p.variable != 0; p = p.coefficients[1]; end; p.value)

"Split a primitive polynomial `p` into `(q, t)` such that `p` has the sign of `q - t`."
function _form(logic::Logic, p::Poly)::Tuple{Poly, Rat}
    return _cached(logic.forms, p) do
        c = _constant_term(p)
        rest = p - constant(c)
        content = _integer_content(rest)
        (_divide(rest, content), -c // content)
    end
end

function _range(knowledge::Knowledge, p::Poly)::Range
    p.variable == 0 && return _point(Rat(p.value))
    # Every polynomial below p in the recursion is evaluated from the ranges of the variables
    x = get(knowledge.ranges, variable(p.variable), EVERYTHING)
    result = _range(knowledge, p.coefficients[1])
    for i in 2:length(p.coefficients)
        iszero(p.coefficients[i]) && continue
        result = _plus(result, _times(_range(knowledge, p.coefficients[i]), _power(x, i - 1)))
        result.low_kind == result.high_kind == :none && return result
    end
    return result
end

"The signs that the primitive polynomial `p` can have under the assumptions, or more."
function known_signs(logic::Logic, knowledge::Knowledge, p::Poly)::Signs
    signs = get(knowledge.signs, p, ANY_SIGN)
    count_ones(signs) == 1 && return signs
    q, t = _form(logic, p)
    range = get(knowledge.ranges, q, nothing)
    range === nothing || (signs &= _signs(range, t))
    count_ones(signs) <= 1 && return signs
    return signs & _signs(_range(knowledge, q), t)
end

"Assume an atom. Returns `false` if this contradicts the assumptions, and possibly `true` otherwise."
assume!(logic::Logic, knowledge::Knowledge, a::Formula)::Bool = assume_signs!(logic, knowledge, a, a.polynomial, a.signs)

"Assume that the primitive polynomial `p` has one of the given signs. `a` is the formula that states it."
function assume_signs!(logic::Logic, knowledge::Knowledge, a::Formula, p::Poly, assumed::Signs)::Bool
    q, t = _form(logic, p)
    old_range, old_signs = get(knowledge.ranges, q, nothing), get(knowledge.signs, p, nothing)
    push!(knowledge.changes, (a, p, old_range, old_signs))
    push!(knowledge.facts, a)
    signs = something(old_signs, ANY_SIGN) & assumed
    knowledge.signs[p] = signs
    range = something(old_range, EVERYTHING)
    if signs != NONZERO && signs != ANY_SIGN
        closed = iszero(signs & ZERO) ? :open : :closed
        range = _intersect(range, Range(t, iszero(signs & NEGATIVE) ? closed : :none,
                                        t, iszero(signs & POSITIVE) ? closed : :none))
    end
    knowledge.ranges[q] = range
    return signs != 0x00 && !_isempty(range)
end

"Undo all assumptions after the first `n`."
function _forget!(logic::Logic, knowledge::Knowledge, n::Int)
    while length(knowledge.changes) > n
        _, p, range, signs = pop!(knowledge.changes)
        pop!(knowledge.facts)
        q, _ = _form(logic, p)
        range === nothing ? delete!(knowledge.ranges, q) : (knowledge.ranges[q] = range)
        signs === nothing ? delete!(knowledge.signs, p) : (knowledge.signs[p] = signs)
    end
end

"""
    assuming(logic::Logic, formulas::Formula...)::Knowledge

Assume all formulas. Only their atoms outside of disjunctions are used.
"""
function assuming(logic::Logic, formulas::Formula...)::Knowledge
    knowledge = Knowledge()
    f = conjunction(logic, formulas...)
    for g in (f.kind == CONJUNCTION ? f.parts : (f,))
        g.kind == ATOM && assume!(logic, knowledge, g)
    end
    return knowledge
end

function _simplify_atom(logic::Logic, a::Formula, knowledge::Knowledge)::Formula
    possible = known_signs(logic, knowledge, a.polynomial)
    signs = a.signs & possible
    signs == 0x00 && return logic.no
    signs == possible && return logic.yes
    return _simple_atom(logic, a.polynomial, signs)
end

"""
Merge the atoms of a conjunction that have the same polynomial, and remove every atom that the
remaining ones imply.
"""
function _drop_implied(logic::Logic, atoms::Vector{Formula})::Vector{Formula}
    merged = Dict{Poly, Signs}()
    order = Poly[]
    for a in atoms
        haskey(merged, a.polynomial) || push!(order, a.polynomial)
        merged[a.polynomial] = get(merged, a.polynomial, ANY_SIGN) & a.signs
    end
    result = Formula[_simple_atom(logic, p, merged[p]) for p in order]
    keep = trues(length(result))
    for i in eachindex(result)
        knowledge = Knowledge()
        for j in eachindex(result)
            j != i && keep[j] && assume!(logic, knowledge, result[j])
        end
        iszero(known_signs(logic, knowledge, result[i].polynomial) & ~result[i].signs) && (keep[i] = false)
    end
    return result[keep]
end

"""
    simplify(logic::Logic, f::Formula, knowledge::Knowledge=Knowledge())::Formula

A formula that is equivalent to `f` under the assumptions. In a conjunction, every part is
simplified under the assumption of all atoms, and dually for a disjunction.
"""
function simplify(logic::Logic, f::Formula, knowledge::Knowledge=Knowledge())::Formula
    checkpoint(logic)
    f.kind == CONSTANT && return f
    f.kind == ATOM && return _simplify_atom(logic, f, knowledge)
    f.kind == DISJUNCTION && return negation(logic, simplify(logic, negation(logic, f), knowledge))
    n = length(knowledge.changes)
    atoms, others = Formula[], Formula[]
    for g in f.parts
        if g.kind == ATOM
            g = _simplify_atom(logic, g, knowledge)
            isfalse(g) && return g
            istrue(g) || push!(atoms, g)
        else
            push!(others, g)
        end
    end
    for a in atoms
        assume!(logic, knowledge, a) || (_forget!(logic, knowledge, n); return logic.no)
    end
    # New atoms can simplify the parts before them, so there is a second round
    for round in 1:2
        found = false
        for (i, g) in enumerate(others)
            g = simplify(logic, g, knowledge)
            isfalse(g) && (_forget!(logic, knowledge, n); return g)
            others[i] = g
            for a in (g.kind == CONJUNCTION ? g.parts : (g,))
                a.kind == ATOM || continue
                found = true
                push!(atoms, a)
                assume!(logic, knowledge, a) || (_forget!(logic, knowledge, n); return logic.no)
            end
            if g.kind == ATOM
                others[i] = logic.yes
            elseif g.kind == CONJUNCTION
                others[i] = conjunction(logic, filter(a -> a.kind != ATOM, g.parts))
            end
        end
        found || break
    end
    _forget!(logic, knowledge, n)
    return conjunction(logic, append!(_drop_implied(logic, atoms), others))
end
