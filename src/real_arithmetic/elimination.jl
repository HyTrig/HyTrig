"""
    elimination.jl

Quantifier elimination for real arithmetic. A variable that occurs at most quadratically is
eliminated by virtual substitution (Loos and Weispfenning): the formula holds for some value iff
it holds at minus infinity, at a root of one of its polynomials or just after such a root. All
other cases use the sign tables of Cohen and Hörmander, which work for every degree.

# Functions:
- `exists(logic, x, f)`, `forall(logic, x, f)`: Eliminate one variable.
- `exists(logic, xs, f)`, `forall(logic, xs, f)`: Eliminate several variables, in a good order.

# Authors:
-
"""

# --------------------------------------------------------------------------- #
# Test points
# --------------------------------------------------------------------------- #

"""
    TestPoint

The value `(a + b √c) / d`, or just after it if `epsilon` is set. Its `guard` ensures that
`d ≠ 0` and `c ≥ 0`. `b` is zero for a rational value.
"""
struct TestPoint
    a::Poly
    b::Poly
    c::Poly
    d::Poly
    epsilon::Bool
    guard::Formula
end

# The same coordinates can represent roots under opposite coefficient signs.
_key(t::TestPoint) = (t.a, t.b, t.c, t.d, t.epsilon, t.guard.id)

"`d^n * p(t)`, written as `A + B √c`, with an additional factor `d` if `n` is odd."
function _value(cs::Vector{Poly}, t::TestPoint)::Tuple{Poly, Poly}
    n = length(cs) - 1
    powers = Vector{Poly}(undef, n + 1)
    powers[1] = ONE_POLY
    for k in 1:n
        powers[k+1] = powers[k] * t.d
    end
    A, B = ZERO_POLY, ZERO_POLY
    rational = iszero(t.b)
    for i in n:-1:0
        if rational
            A = A * t.a
        else
            A, B = A * t.a + B * t.b * t.c, A * t.b + B * t.a
        end
        A += cs[i+1] * powers[n-i+1]
    end
    isodd(n) && ((A, B) = (A * t.d, B * t.d))
    return A, B
end

"The formula `A + B √c` has a sign in `signs`, for `c ≥ 0`."
function _root_signs(logic::Logic, A::Poly, B::Poly, c::Poly, signs::Signs)::Formula
    iszero(B) && return atom(logic, A, signs)
    Δ = A * A - B * B * c
    negative(A, B) = disjunction(logic,
        conjunction(logic, atom(logic, A, NEGATIVE), atom(logic, Δ, POSITIVE)),
        conjunction(logic, atom(logic, B, NONPOSITIVE), disjunction(logic, atom(logic, A, NEGATIVE), atom(logic, Δ, NEGATIVE))))
    nonpositive(A, B) = disjunction(logic,
        conjunction(logic, atom(logic, A, NONPOSITIVE), atom(logic, Δ, NONNEGATIVE)),
        conjunction(logic, atom(logic, B, NONPOSITIVE), atom(logic, Δ, NONPOSITIVE)))
    zero = conjunction(logic, product_atom(logic, Poly[A, B], NONPOSITIVE), atom(logic, Δ, ZERO))
    signs == ZERO && return zero
    signs == NONZERO && return negation(logic, zero)
    signs == NEGATIVE && return negative(A, B)
    signs == POSITIVE && return negative(-A, -B)
    signs == NONPOSITIVE && return nonpositive(A, B)
    signs == NONNEGATIVE && return nonpositive(-A, -B)
    throw(ArgumentError("invalid signs $signs"))
end

"The formula `p(t) ∈ signs` for the polynomial with coefficients `cs` in the eliminated variable."
_point_signs(logic::Logic, cs::Vector{Poly}, t::TestPoint, signs::Signs) = _root_signs(logic, _value(cs, t)..., t.c, signs)

_differentiate(cs::Vector{Poly}) = Poly[scale(c, ExactInt(i)) for (i, c) in enumerate(Iterators.drop(cs, 1))]

# The sign of p just after t (or at minus infinity, if t is nothing) is the sign of the first
# nonzero value in a sequence. `values(k)` states that the k-th value has given signs.
function _first_sign(logic::Logic, values, n::Int, signs::Signs, all_zero::Formula)::Formula
    parts = Formula[]
    iszero(signs & ZERO) || push!(parts, all_zero)
    for (sign, wanted) in ((POSITIVE, POSITIVE), (NEGATIVE, NEGATIVE))
        iszero(signs & wanted) && continue
        result = values(n, sign)
        for k in n-1:-1:0
            result = disjunction(logic, values(k, sign), conjunction(logic, values(k, ZERO), result))
        end
        push!(parts, result)
    end
    return disjunction(logic, parts)
end

function _substitute_atom(logic::Logic, a::Formula, x::Int, t::Union{TestPoint, Nothing})::Formula
    cs = coefficients(a.polynomial, x)
    n = length(cs) - 1
    all_zero = conjunction(logic, Formula[atom(logic, c, ZERO) for c in cs])
    if t === nothing
        # At minus infinity the highest coefficient decides first
        values = (k, s) -> atom(logic, cs[n-k+1], isodd(n - k) ? _flip(s) : s)
        return _first_sign(logic, values, n, a.signs, all_zero)
    end
    t.epsilon || return _point_signs(logic, cs, t, a.signs)
    derivatives = Vector{Vector{Poly}}(undef, n + 1)
    derivatives[1] = cs
    for k in 1:n
        derivatives[k+1] = _differentiate(derivatives[k])
    end
    values = (k, s) -> _point_signs(logic, derivatives[k+1], t, s)
    return _first_sign(logic, values, n, a.signs, all_zero)
end

"`f` with `x` replaced by the test point, or by minus infinity if `t` is `nothing`."
function _substitute_point(logic::Logic, f::Formula, x::Int, t::Union{TestPoint, Nothing})::Formula
    cache = Dict{Int, Formula}()
    return _map_atoms(a -> _substitute_atom(logic, a, x, t), logic, f, _bit(x), cache)
end

"""
    _roots(logic, cs, signs)

The test points for the atom "the polynomial with coefficients `cs` has a sign in `signs`",
of degree one or two in the eliminated variable. A formula in negation normal form that holds
somewhere holds at minus infinity or at the left end of an interval on which it holds. There
some atom turns from false to true, so only those roots are needed at which this can happen:
the root itself if the atom is weak, and just after it otherwise. For `a x + b ≤ 0` this is the
root for `a < 0`, and for a quadratic `p ≤ 0` it is the root `(-b - √Δ) / 2a`.
"""
function _roots(logic::Logic, cs::Vector{Poly}, signs::Signs)::Vector{TestPoint}
    result = TestPoint[]
    epsilon = iszero(signs & ZERO)
    # Whether the atom can turn true at the smaller (lower = true) or larger root of a quadratic
    # with positive leading coefficient, and the sign of a linear coefficient that is needed
    falling = signs == NEGATIVE || signs == NONPOSITIVE
    rising = signs == POSITIVE || signs == NONNEGATIVE
    linear_signs = falling ? NEGATIVE : rising ? POSITIVE : NONZERO
    linear(c0, c1, guard) = TestPoint(-c0, ZERO_POLY, ZERO_POLY, c1, epsilon,
                                      conjunction(logic, guard, atom(logic, c1, linear_signs)))
    if length(cs) == 2
        push!(result, linear(cs[1], cs[2], logic.yes))
        return result
    end
    c0, c1, c2 = cs
    if !(isconstant(c2) || isconstant(c1) && iszero(c1))
        push!(result, linear(c0, c1, atom(logic, c2, ZERO)))
    end
    disc = c1 * c1 - scale(c2 * c0, ExactInt(4))
    guard = conjunction(logic, atom(logic, c2, NONZERO), atom(logic, disc, NONNEGATIVE))
    isfalse(guard) && return result
    root = _square_root(disc)
    d = scale(c2, ExactInt(2))
    # (-c1 + √Δ) / 2 c2 is the larger root for c2 > 0, where `rising` atoms turn true
    plus, minus = !falling, !rising
    if root !== nothing
        # The sign of a nonconstant square root is unknown, so both roots are tested
        isconstant(root) || (plus = minus = true)
        plus && push!(result, TestPoint(-c1 + root, ZERO_POLY, ZERO_POLY, d, epsilon, guard))
        minus && push!(result, TestPoint(-c1 - root, ZERO_POLY, ZERO_POLY, d, epsilon, guard))
    else
        plus && push!(result, TestPoint(-c1, ONE_POLY, disc, d, epsilon, guard))
        minus && push!(result, TestPoint(-c1, -ONE_POLY, disc, d, epsilon, guard))
    end
    return result
end

# --------------------------------------------------------------------------- #
# Virtual substitution
# --------------------------------------------------------------------------- #

function _disjoin_points(logic::Logic, f::Formula, x::Int, points::Vector{TestPoint}, rest::Vector{Formula},
                         knowledge::Knowledge)::Formula
    parts = rest
    seen = Set{Any}()
    for t in points
        isfalse(t.guard) && continue
        _key(t) in seen && continue
        push!(seen, _key(t))
        value = _substitute_point(logic, f, x, t)
        isfalse(value) && continue
        part = simplify(logic, conjunction(logic, t.guard, value), knowledge)
        istrue(part) && return part
        push!(parts, part)
    end
    return disjunction(logic, parts)
end

function _virtual_substitution(logic::Logic, f::Formula, x::Int, knowledge::Knowledge)::Formula
    points = TestPoint[]
    for a in _atoms(f)
        mentions(a.polynomial, x) || continue
        append!(points, _roots(logic, coefficients(a.polynomial, x), a.signs))
    end
    infinity = simplify(logic, _substitute_point(logic, f, x, nothing), knowledge)
    istrue(infinity) && return infinity
    return _disjoin_points(logic, f, x, points, Formula[infinity], knowledge)
end

# ∃x (p = 0 ∧ rest): x is a root of p, or p vanishes identically
function _solve_equation(logic::Logic, f::Formula, equation::Formula, x::Int, context::Formula,
                         knowledge::Knowledge)::Formula
    cs = coefficients(equation.polynomial, x)
    rest = Formula[]
    if !any(c -> isconstant(c) && !iszero(c), cs)
        others = conjunction(logic, filter(g -> g !== equation, f.parts))
        vanishing = conjunction(logic, Formula[atom(logic, c, ZERO) for c in cs])
        push!(rest, simplify(logic, conjunction(logic, vanishing, exists(logic, x, others, context)), knowledge))
    end
    return _disjoin_points(logic, f, x, _roots(logic, cs, ZERO), rest, knowledge)
end

# --------------------------------------------------------------------------- #
# Sign tables
# --------------------------------------------------------------------------- #

"""
    Tables

The state of a computation of sign tables for the variable `x`. `knowledge` holds the signs
of the polynomials in the other variables that have been fixed by case distinctions.
"""
struct Tables
    logic::Logic
    x::Int
    knowledge::Knowledge
    depth::Base.RefValue{Int}
end

"""
The largest nesting of sign determinations in a sign table computation. Every level costs
about ten stack frames, and a computation with more of them does not finish anyway.
"""
const MAX_NESTING = 800

"""
A continuation of the sign table computation. Closures that capture closures have nested
types, so every level would be compiled anew; this wrapper keeps the types flat.
"""
struct Continuation
    f::Any
end

(c::Continuation)(arguments...) = c.f(arguments...)::Formula
_wrap(f) = f isa Continuation ? f : Continuation(f)

"Call `continuation(sign)` for every possible sign of `p`, which does not contain `x`."
function _cases(next, k::Tables, p::Poly)::Formula
    k.depth[] >= MAX_NESTING && throw(Exhausted("the sign table needs too many case distinctions"))
    k.depth[] += 1
    try
        return _split(_wrap(next), k, p)
    finally
        k.depth[] -= 1
    end
end

function _split(continuation::Continuation, k::Tables, p::Poly)::Formula
    isconstant(p) && return continuation(_signum(p.value))
    q, flip = primitive(p)
    possible = known_signs(k.logic, k.knowledge, q)
    count_ones(possible) == 1 && return continuation(flip * (possible == POSITIVE ? 1 : possible == NEGATIVE ? -1 : 0))
    parts = Formula[]
    for sign in (-1, 0, 1)
        signs = _signs(sign * flip)
        iszero(possible & signs) && continue
        n = length(k.knowledge.changes)
        condition = atom(k.logic, p, _signs(sign))
        if assume_signs!(k.logic, k.knowledge, condition, q, signs)
            result = continuation(sign)
            isfalse(result) || push!(parts, conjunction(k.logic, condition, result))
        end
        _forget!(k.logic, k.knowledge, n)
    end
    return disjunction(k.logic, parts)
end

"`p` divided by the positive common divisor of its integer coefficients, which keeps its sign."
function _positive_part(p::Poly)::Poly
    q, sign = primitive(p)
    return sign < 0 ? -q : q
end

"A polynomial in `x` with a known nonzero leading coefficient, or a constant with a known sign."
struct Normal
    polynomial::Poly
    degree::Int
    sign::Int
end

"Remove leading coefficients that vanish, by case distinction."
function _normalize(next, k::Tables, p::Poly)::Formula
    continuation = _wrap(next)
    cs = coefficients(p, k.x)
    function trim(n)
        n == 0 && return _cases(sign -> continuation(Normal(cs[1], 0, sign)), k, cs[1])
        return _cases(k, cs[n+1]) do sign
            sign == 0 ? trim(n - 1) : continuation(Normal(_positive_part(from_coefficients(cs[1:n+1], k.x)), n, sign))
        end
    end
    return trim(length(cs) - 1)
end

function _normalize_all(next, k::Tables, ps::Vector{Poly}, done::Vector{Normal}=Normal[])::Formula
    continuation = _wrap(next)
    length(done) == length(ps) && return continuation(done)
    return _normalize(k, ps[length(done)+1]) do normal
        _normalize_all(continuation, k, ps, [done; normal])
    end
end

"""
    _table(continuation, k::Tables, ps::Vector{Normal})

Call `continuation(table)` with the signs of the polynomials `ps`, which have degree one or
more, on the real line. Row `2i` of the table belongs to the `i`-th root of any of them, and
the odd rows to the intervals between the roots.
"""
function _table(next, k::Tables, ps::Vector{Normal})::Formula
    continuation = _wrap(next)
    checkpoint(k.logic)
    isempty(ps) && return continuation(zeros(Int8, 1, 0))
    i = argmax([p.degree for p in ps])
    p = ps[i]
    others = Normal[q for (j, q) in enumerate(ps) if j != i]
    derivative_p = derivative(p.polynomial, k.x)
    qs = p.degree >= 2 ? [others; Normal(derivative_p, p.degree - 1, p.sign)] : others
    # The sign of p at a root of q is the sign of the remainder of p divided by q
    remainders = map(qs) do q
        g, e = pseudo_remainder(p.polynomial, q.polynomial, k.x)
        _positive_part(q.sign < 0 && isodd(e) ? -g : g)
    end
    return _normalize_all(k, remainders) do gs
        constant = [g.degree == 0 for g in gs]
        inner = [qs; gs[.!constant]]
        _unique_table(k, inner) do inner_table
            rows = _deduce(inner_table, p, qs, gs, constant)
            # Columns of the result: p and qs. Remove the derivative of p again.
            keep = p.degree >= 2 ? collect(1:length(qs)) : collect(1:length(qs) + 1)
            table = _project(rows, keep)
            # Restore the order of ps
            order = Int[j < i ? j + 1 : j > i ? j : 1 for j in eachindex(ps)]
            continuation(table[:, order])
        end
    end
end

"`_table` for polynomials that may repeat. Each distinct one gets a single column."
function _unique_table(next, k::Tables, ps::Vector{Normal})::Formula
    continuation = _wrap(next)
    distinct = unique(n -> n.polynomial, ps)
    length(distinct) == length(ps) && return _table(continuation, k, ps)
    index = Dict(n.polynomial => i for (i, n) in enumerate(distinct))
    columns = Int[index[n.polynomial] for n in ps]
    return _table(table -> continuation(table[:, columns]), k, distinct)
end

"The table for `p` and `qs` (first column p) from the table for `qs` and the nonconstant remainders."
function _deduce(inner::Matrix{Int8}, p::Normal, qs::Vector{Normal}, gs::Vector{Normal}, constant::Vector{Bool})::Matrix{Int8}
    nq = length(qs)
    column = cumsum(.!constant) .+ nq
    remainder_sign(row, j) = constant[j] ? Int8(gs[j].sign) : inner[row, column[j]]
    # Roots of the qs with the sign of p there
    points = Tuple{Int, Int8}[]
    for row in 2:2:size(inner, 1)
        j = findfirst(c -> iszero(inner[row, c]), 1:nq)
        j === nothing || push!(points, (row, remainder_sign(row, j)))
    end
    rows = Vector{Vector{Int8}}()
    left = Int8(isodd(p.degree) ? -p.sign : p.sign)
    for m in 0:length(points)
        interval = m == 0 ? 1 : points[m][1] + 1
        right = m == length(points) ? Int8(p.sign) : points[m+1][2]
        signs = inner[interval, 1:nq]
        if left * right < 0
            # p is monotone between two roots of its derivative, so it has exactly one root there
            push!(rows, [left; signs], [Int8(0); signs], [right; signs])
        else
            push!(rows, [left != 0 ? left : right; signs])
        end
        m == length(points) && break
        push!(rows, [points[m+1][2]; inner[points[m+1][1], 1:nq]])
        left = points[m+1][2]
    end
    return permutedims(reduce(hcat, rows))
end

"Keep the given columns and remove the roots at which none of them vanishes."
function _project(table::Matrix{Int8}, keep::Vector{Int})::Matrix{Int8}
    rows = Int[1]
    for row in 2:2:size(table, 1)
        any(c -> iszero(table[row, c]), keep) || continue
        push!(rows, row, row + 1)
    end
    return table[rows, keep]
end

function _sign_tables(logic::Logic, f::Formula, x::Int, knowledge::Knowledge)::Formula
    k = Tables(logic, x, knowledge, Ref(0))
    atoms = filter(a -> mentions(a.polynomial, x), _atoms(f))
    polynomials = unique!(Poly[a.polynomial for a in atoms])
    return _normalize_all(k, polynomials) do normals
        moving = findall(n -> n.degree > 0, normals)
        _unique_table(k, normals[moving]) do table
            column = Dict(polynomials[j] => c for (c, j) in enumerate(moving))
            constants = Dict(polynomials[j] => n.polynomial for (j, n) in enumerate(normals) if n.degree == 0)
            cells = map(1:size(table, 1)) do row
                _map_atoms(logic, f, _bit(x)) do a
                    c = get(column, a.polynomial, 0)
                    c == 0 ? atom(logic, constants[a.polynomial], a.signs) :
                        truth(logic, !iszero(a.signs & _signs(Int(table[row, c]))))
                end
            end
            simplify(logic, disjunction(logic, cells), k.knowledge)
        end
    end
end

# --------------------------------------------------------------------------- #
# Elimination
# --------------------------------------------------------------------------- #

"If `x` occurs only in powers of `x^g`, the formula with `x^g` replaced by `x` and `g`."
function _reduce_degree(logic::Logic, f::Formula, x::Int)::Tuple{Formula, Int}
    g = 0
    for a in _atoms(f), (i, c) in enumerate(coefficients(a.polynomial, x))
        iszero(c) || (g = gcd(g, i - 1))
    end
    g <= 1 && return f, 1
    reduced = _map_atoms(logic, f, _bit(x)) do a
        cs = coefficients(a.polynomial, x)
        atom(logic, from_coefficients(cs[1:g:end], x), a.signs)
    end
    return reduced, g
end

_max_degree(f::Formula, x::Int) = maximum(a -> degree(a.polynomial, x), _atoms(f); init=0)

"""
    exists(logic::Logic, x::Int, f::Formula, context::Formula=truth(logic, true))::Formula

A quantifier-free formula that is equivalent to `∃x f` wherever `context` holds. The context
must not contain `x`; it prunes the case distinctions.
"""
function exists(logic::Logic, x::Int, f::Formula, context::Formula=logic.yes)::Formula
    mentions(f, x) || return f
    mentions(context, x) && throw(ArgumentError("the context contains the eliminated variable"))
    key = (x, f.id, context.id)
    return _cached(logic.eliminated, key) do
        checkpoint(logic)
        _exists(logic, x, f, context)
    end
end

"""
`a^D p(N / a)` for `y = N / a` with a positive integer `a`, where `D` is the degree of `p` in
`y`. It has the sign of `p` at that value of `y`.
"""
function _substitute_fraction(p::Poly, y::Int, N::Poly, a::ExactInt)::Poly
    mentions(p, y) || return p
    cs = coefficients(p, y)
    D = length(cs) - 1
    result = ZERO_POLY
    power = ONE_POLY
    for k in 0:D
        result += scale(cs[k+1] * power, a^(D - k))
        power *= N
    end
    return result
end

"""
`f` with the variables replaced that equations of the context determine. An equation qualifies
if it is linear in its highest variable with a constant coefficient, and only replaces that
variable by lower ones, so repeated replacements end. The result is equivalent to `f` wherever
the context holds.
"""
function _use_equations(logic::Logic, f::Formula, context::Formula)::Formula
    parts = context.kind == CONJUNCTION ? context.parts : Formula[context]
    equations = Poly[a.polynomial for a in parts if a.kind == ATOM && a.signs == ZERO]
    while !isempty(equations)
        p = popfirst!(equations)
        y = p.variable
        (y != 0 && mentions(f, y) && length(p.coefficients) == 2 && isconstant(p.coefficients[2])) || continue
        rest, a = coefficients(p, y)
        a = constant_value(a)
        N = _negative(a) ? rest : -rest
        a = abs(a)
        f = _map_atoms(logic, f, _bit(y)) do g
            atom(logic, _substitute_fraction(g.polynomial, y, N, a), g.signs)
        end
        equations = Poly[_substitute_fraction(q, y, N, a) for q in equations]
    end
    return f
end

function _exists(logic::Logic, x::Int, f::Formula, context::Formula)::Formula
    reduced = _use_equations(logic, f, context)
    reduced === f || return exists(logic, x, reduced, context)
    f.kind == DISJUNCTION && return disjunction(logic, Formula[exists(logic, x, g, context) for g in f.parts])
    knowledge = assuming(logic, context)
    if f.kind == CONJUNCTION && any(g -> !mentions(g, x), f.parts)
        outside = conjunction(logic, filter(g -> !mentions(g, x), f.parts))
        inside = conjunction(logic, filter(g -> mentions(g, x), f.parts))
        inner = exists(logic, x, inside, conjunction(logic, context, outside))
        return simplify(logic, conjunction(logic, outside, inner), knowledge)
    end
    f.variables == _bit(x) && return truth(logic, satisfiable_line(logic, f, x))
    reduced, g = _reduce_degree(logic, f, x)
    if g > 1
        iseven(g) && (reduced = conjunction(logic, reduced, atom(logic, variable(x), NONNEGATIVE)))
        return exists(logic, x, reduced, context)
    end
    if f.kind == CONJUNCTION
        equations = filter(a -> a.kind == ATOM && a.signs == ZERO && degree(a.polynomial, x) <= 2, f.parts)
        if !isempty(equations)
            equation = argmin(a -> (degree(a.polynomial, x), formula_size(a)), equations)
            return _solve_equation(logic, f, equation, x, context, knowledge)
        end
    end
    _max_degree(f, x) <= 2 && return _virtual_substitution(logic, f, x, knowledge)
    # A sign table grows exponentially with the number of polynomials. Distributing over a
    # disjunction leaves smaller conjunctions, and those without high degrees in `x` are solved
    # by virtual substitution.
    f.kind == CONJUNCTION || return _sign_tables(logic, f, x, knowledge)
    choices = filter(g -> g.kind == DISJUNCTION && mentions(g, x), f.parts)
    isempty(choices) && return _sign_tables(logic, f, x, knowledge)
    split = argmin(g -> (_max_degree(g, x) <= 2, length(g.parts)), choices)
    others = Formula[g for g in f.parts if g !== split]
    terms = Formula[simplify(logic, conjunction(logic, push!(copy(others), h)), knowledge) for h in split.parts]
    return disjunction(logic, Formula[exists(logic, x, term, context) for term in terms])
end

forall(logic::Logic, x::Int, f::Formula, context::Formula=logic.yes)::Formula =
    negation(logic, exists(logic, x, negation(logic, f), context))

# Variables with an equation first, then low degrees, then few atoms
function _cost(f::Formula, x::Int)
    atoms = filter(a -> mentions(a.polynomial, x), _atoms(f))
    equation = any(a -> a.signs == ZERO && degree(a.polynomial, x) == 1, atoms)
    return (!equation, maximum(a -> degree(a.polynomial, x), atoms; init=0), length(atoms))
end

"""
    exists(logic::Logic, xs, f::Formula, context::Formula=truth(logic, true))::Formula

Eliminate all variables in `xs`. The next variable is chosen by the current formula. The
result is equivalent wherever `context` holds, which must not contain any of `xs`.
"""
function exists(logic::Logic, xs::AbstractVector{Int}, f::Formula, context::Formula=logic.yes)::Formula
    remaining = collect(xs)
    while !isempty(remaining)
        filter!(x -> mentions(f, x), remaining)
        isempty(remaining) && break
        x = argmin(x -> _cost(f, x), remaining)
        f = exists(logic, x, f, context)
        filter!(!=(x), remaining)
    end
    return f
end

forall(logic::Logic, xs::AbstractVector{Int}, f::Formula, context::Formula=logic.yes)::Formula =
    negation(logic, exists(logic, xs, negation(logic, f), context))
