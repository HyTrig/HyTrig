"""
    simplex.jl

Exact linear programming for the simplification of formulas with several variables. Every
product of variables counts as a variable of its own. So a system without a solution
is really unsatisfiable, and all simplifications are correct for nonlinear polynomials as well.
They are just not complete for them.

# Types:
- `Simplex`: A system of bounds on linear forms, with exact strict bounds.

# Functions:
- `minimize(logic, f, domain)`: An equivalent formula on `domain` without redundant parts.

# Authors:
-
"""

"A number plus a multiple of an arbitrarily small positive number, which expresses strict bounds."
struct Near
    value::Rat
    shift::Rat
end

const ZERO_NEAR = Near(zero(Rat), zero(Rat))
Base.:+(a::Near, b::Near) = Near(a.value + b.value, a.shift + b.shift)
Base.:-(a::Near, b::Near) = Near(a.value - b.value, a.shift - b.shift)
_times(a::Near, c::Rat) = Near(a.value * c, a.shift * c)
Base.:<(a::Near, b::Near) = a.value < b.value || a.value == b.value && a.shift < b.shift

const Bound = Union{Near, Nothing}

"""
    Simplex

The tableau method of Dutertre and de Moura. Row `i` expresses the variable `basic[i]` by the
other ones. These always satisfy their bounds, so removing a bound needs no computation.
"""
mutable struct Simplex
    const logic::Logic
    const monomials::Dict{Vector{Pair{Int, Int}}, Int}
    const forms::Dict{Poly, Int}
    rows::Vector{Vector{Rat}}
    basic::Vector{Int}
    row_of::Vector{Int}
    value::Vector{Near}
    lower::Vector{Bound}
    upper::Vector{Bound}
    changes::Vector{Tuple{Int, Bound, Bound}}
    feasible::Bool
end

Simplex(logic::Logic) = Simplex(logic, Dict(), Dict(), [], [], [], [], [], [], [], true)

function _add_column!(s::Simplex)::Int
    foreach(row -> push!(row, zero(Rat)), s.rows)
    push!(s.row_of, 0)
    push!(s.value, ZERO_NEAR)
    push!(s.lower, nothing)
    push!(s.upper, nothing)
    return length(s.value)
end

function _each_term(visit, p::Poly, monomial::Vector{Pair{Int, Int}}=Pair{Int, Int}[])
    if p.variable == 0
        iszero(p.value) || visit(monomial, p.value)
        return
    end
    for (i, c) in enumerate(p.coefficients)
        _each_term(visit, c, i == 1 ? monomial : [monomial; p.variable => i - 1])
    end
end

"The column of a polynomial without constant term."
function _column!(s::Simplex, q::Poly)::Int
    return get!(s.forms, q) do
        terms = Tuple{Int, ExactInt}[]
        _each_term(q) do monomial, c
            push!(terms, (get!(() -> _add_column!(s), s.monomials, monomial), c))
        end
        length(terms) == 1 && isone(terms[1][2]) && return terms[1][1]
        column = _add_column!(s)
        row = zeros(Rat, column)
        value = ZERO_NEAR
        for (j, c) in terms
            value += _times(s.value[j], Rat(c))
            if s.row_of[j] == 0
                row[j] += c
            else
                for (k, x) in enumerate(s.rows[s.row_of[j]])
                    iszero(x) || (row[k] += x * c)
                end
            end
        end
        push!(s.rows, row)
        push!(s.basic, column)
        s.row_of[column] = length(s.rows)
        s.value[column] = value
        return column
    end
end

function _set_value!(s::Simplex, j::Int, value::Near)
    difference = value - s.value[j]
    s.value[j] = value
    for (i, row) in enumerate(s.rows)
        iszero(row[j]) || (s.value[s.basic[i]] += _times(difference, row[j]))
    end
end

function _bound!(s::Simplex, j::Int, low::Bound, high::Bound)
    old_low, old_high = s.lower[j], s.upper[j]
    push!(s.changes, (j, old_low, old_high))
    low !== nothing && (old_low === nothing || old_low < low) && (s.lower[j] = low)
    high !== nothing && (old_high === nothing || high < old_high) && (s.upper[j] = high)
    low, high = s.lower[j], s.upper[j]
    low !== nothing && high !== nothing && high < low && return (s.feasible = false; nothing)
    if s.row_of[j] == 0
        low !== nothing && s.value[j] < low && _set_value!(s, j, low)
        high !== nothing && high < s.value[j] && _set_value!(s, j, high)
    end
    return
end

"Add an atom to the system. Conditions of the form `p != 0` are ignored."
function _assert!(s::Simplex, p::Poly, signs::Signs)
    q, t = _form(s.logic, p)
    j = _column!(s, q)
    closed = iszero(signs & ZERO) ? Rat(1) : zero(Rat)
    low = signs == NONZERO || !iszero(signs & NEGATIVE) ? nothing : Near(t, closed)
    high = signs == NONZERO || !iszero(signs & POSITIVE) ? nothing : Near(t, -closed)
    _bound!(s, j, low, high)
end

_level(s::Simplex) = length(s.changes)

function _retract!(s::Simplex, level::Int)
    while length(s.changes) > level
        j, low, high = pop!(s.changes)
        s.lower[j], s.upper[j] = low, high
    end
    s.feasible = true
end

function _pivot!(s::Simplex, i::Int, j::Int)
    row = s.rows[i]
    old = s.basic[i]
    inverse = inv(row[j])
    for k in eachindex(row)
        iszero(row[k]) || (row[k] = -row[k] * inverse)
    end
    row[j] = zero(Rat)
    row[old] = inverse
    s.basic[i] = j
    s.row_of[j], s.row_of[old] = i, 0
    for (k, other) in enumerate(s.rows)
        k == i && continue
        c = other[j]
        iszero(c) && continue
        other[j] = zero(Rat)
        for m in eachindex(row)
            iszero(row[m]) || (other[m] += c * row[m])
        end
    end
end

"Whether the bounds have a common solution."
function _feasible!(s::Simplex)::Bool
    s.feasible || return false
    while true
        checkpoint(s.logic)
        # Bland's rule guarantees termination
        leaving, below = 0, false
        for (i, j) in enumerate(s.basic)
            low, high = s.lower[j], s.upper[j]
            is_below = low !== nothing && s.value[j] < low
            (is_below || high !== nothing && high < s.value[j]) || continue
            (leaving == 0 || j < s.basic[leaving]) && ((leaving, below) = (i, is_below))
        end
        leaving == 0 && return true
        row = s.rows[leaving]
        entering = 0
        for (j, c) in enumerate(row)
            iszero(c) && continue
            increase = below == (c > 0)
            limit = increase ? s.upper[j] : s.lower[j]
            if limit === nothing || (increase ? s.value[j] < limit : limit < s.value[j])
                entering = j
                break
            end
        end
        entering == 0 && return (s.feasible = false)
        j = s.basic[leaving]
        target = (below ? s.lower[j] : s.upper[j])::Near
        change = _times(target - s.value[j], inv(row[entering]))
        _set_value!(s, entering, s.value[entering] + change)
        _pivot!(s, leaving, entering)
    end
end

_negated_signs(signs::Signs) = signs == ZERO ? (NEGATIVE, POSITIVE) : (_complement(signs),)

"The largest number of conjunctions that are computed to simplify a formula."
const MAX_CASES = 96

"The largest number of case distinctions to show that a part of a formula is redundant."
const MAX_BRANCHES = 400

# All satisfiable conjunctions of atoms whose disjunction is f, or nothing if there are too many
function _cases(s::Simplex, f::Formula)::Union{Vector{Vector{Formula}}, Nothing}
    result = Vector{Formula}[]
    chosen = Formula[]
    # Atoms first, then the smallest disjunctions
    order(parts) = sort(parts; by=g -> g.kind == ATOM ? 0 : g.kind == CONJUNCTION ? 1 : 1 + length(g.parts))
    function visit(pending::Vector{Formula})::Bool
        isempty(pending) && return (push!(result, copy(chosen)); length(result) <= MAX_CASES)
        g, rest = pending[1], pending[2:end]
        g.kind == CONJUNCTION && return visit(order([g.parts; rest]))
        for a in (g.kind == ATOM ? (g,) : g.parts)
            if a.kind != ATOM
                visit(order([a.kind == CONJUNCTION ? a.parts : [a]; rest])) || return false
                continue
            end
            level, count = _level(s), length(chosen)
            _assert!(s, a.polynomial, a.signs)
            push!(chosen, a)
            # A further disjunction can be skipped if it contains a chosen atom
            fine = !_feasible!(s) || visit(filter(h -> h.kind != DISJUNCTION || !any(b -> b === a, h.parts), rest))
            resize!(chosen, count)
            _retract!(s, level)
            fine || return false
        end
        return true
    end
    return visit(Formula[f]) ? unique!(c -> Set(a.id for a in c), result) : nothing
end

# Whether the current system implies one of the given conjunctions. `false` may also mean unknown.
function _covered!(s::Simplex, cases::Vector{Vector{Formula}}, i::Int, budget::Base.RefValue{Int})::Bool
    _feasible!(s) || return true
    i > length(cases) && return false
    (budget[] -= 1) < 0 && return false
    start = _level(s)
    for a in cases[i]
        _assert!(s, a.polynomial, a.signs)
    end
    disjoint = !_feasible!(s)
    _retract!(s, start)
    disjoint && return _covered!(s, cases, i + 1, budget)
    for a in cases[i]
        for signs in _negated_signs(a.signs)
            level = _level(s)
            _assert!(s, a.polynomial, signs)
            covered = _covered!(s, cases, i + 1, budget)
            _retract!(s, level)
            covered || (_retract!(s, start); return false)
        end
        a.signs == NONZERO || _assert!(s, a.polynomial, a.signs)
    end
    _retract!(s, start)
    return true
end

function _covered!(s::Simplex, atoms, cases::Vector{Vector{Formula}})::Bool
    level = _level(s)
    for (p, signs) in atoms
        _assert!(s, p, signs)
    end
    result = _covered!(s, cases, 1, Ref(MAX_BRANCHES))
    _retract!(s, level)
    return result
end

_pair(a::Formula) = (a.polynomial, a.signs)

# Extend every case as far as possible within the union, then remove the superfluous ones
function _merge_cases!(s::Simplex, cases::Vector{Vector{Formula}})::Vector{Vector{Formula}}
    for i in eachindex(cases)
        others = Vector{Formula}[c for (j, c) in enumerate(cases) if j != i]
        for a in copy(cases[i])
            rest = filter(b -> b !== a, cases[i])
            if all(signs -> _covered!(s, [_pair.(rest); (a.polynomial, signs)], others), _negated_signs(a.signs))
                cases[i] = rest
            end
        end
    end
    sort!(cases; by=length, rev=true)
    i = 1
    while i <= length(cases)
        others = Vector{Formula}[c for (j, c) in enumerate(cases) if j != i]
        _covered!(s, _pair.(cases[i]), others) ? deleteat!(cases, i) : (i += 1)
    end
    return cases
end

"Assume a domain, together with the resulting bounds on products of variables."
function _restrict!(s::Simplex, domain::Vector{Formula}, f::Formula)
    knowledge = Knowledge()
    for a in domain
        assume!(s.logic, knowledge, a)
        _assert!(s, a.polynomial, a.signs)
    end
    foreach(a -> _column!(s, first(_form(s.logic, a.polynomial))), _atoms(f))
    for (monomial, j) in collect(s.monomials)
        length(monomial) == 1 && last(monomial[1]) == 1 && continue
        range = _point(Rat(1))
        for (x, n) in monomial
            range = _times(range, _power(get(knowledge.ranges, variable(x), EVERYTHING), n))
        end
        _bound!(s, j, range.low_kind == :none ? nothing : Near(range.low, Rat(range.low_kind == :open ? 1 : 0)),
                range.high_kind == :none ? nothing : Near(range.high, Rat(range.high_kind == :open ? -1 : 0)))
    end
end

# Common atoms are stated once
function _join_cases(logic::Logic, cases::Vector{Vector{Formula}})::Formula
    isempty(cases) && return logic.no
    common = reduce(intersect, cases)
    rests = Formula[conjunction(logic, setdiff(c, common)) for c in cases]
    return conjunction(logic, push!(copy(common), disjunction(logic, rests)))
end

"""
    minimize(logic::Logic, f::Formula, domain::Formula=truth(logic, true))::Formula

A formula that is equivalent to `f` wherever `domain` holds, with few and mostly minimal
conjunctions of atoms.
"""
function minimize(logic::Logic, f::Formula, domain::Formula=truth(logic, true))::Formula
    parts = domain.kind == CONJUNCTION ? domain.parts : Formula[domain]
    f = simplify(logic, f, assuming(logic, domain))
    (f.kind == CONSTANT || f.kind == ATOM && count_ones(f.variables) > 1) && return f
    if count_ones(f.variables) == 1
        x = trailing_zeros(f.variables) + 1
        return solve_line(logic, f, x, conjunction(logic, filter(g -> g.variables == f.variables, parts)))
    end
    s = Simplex(logic)
    _restrict!(s, filter(g -> g.kind == ATOM, parts), f)
    _feasible!(s) || return logic.no
    cases = _cases(s, f)
    cases === nothing && return f
    return _join_cases(logic, _merge_cases!(s, cases))
end
