"""
    formulas.jl

Quantifier-free formulas in negation normal form. An atom states that the sign of a
polynomial belongs to a set of signs. Equal formulas are the same object, so they are
compared in constant time and work on a repeated part is done only once.

# Types:
- `Formula`: A shared formula.
- `Logic`: The table of all formulas, with caches and the time limit.
- `Interrupted`: Thrown if the time limit is exceeded.

# Functions:
- `truth(logic, value)`, `atom(logic, p, signs)`, `compare(logic, p, relation)`: Basic formulas.
- `conjunction(logic, parts)`, `disjunction(logic, parts)`, `negation(logic, f)`: Boolean combinations.
- `substitute(logic, f, values)`: Replace variables by polynomials.
- `trim!(logic, live)`: Remove unused formulas from the table.

# Authors:
-
"""

"A set of signs."
const Signs = UInt8
const NEGATIVE = 0x01
const ZERO = 0x02
const POSITIVE = 0x04
const NONPOSITIVE = NEGATIVE | ZERO
const NONNEGATIVE = POSITIVE | ZERO
const NONZERO = NEGATIVE | POSITIVE
const ANY_SIGN = 0x07

_signs(sign::Int)::Signs = sign < 0 ? NEGATIVE : sign > 0 ? POSITIVE : ZERO
_complement(signs::Signs)::Signs = ANY_SIGN & ~signs
_flip(signs::Signs)::Signs = (signs & ZERO) | (signs & NEGATIVE) << 2 | (signs & POSITIVE) >> 2

@enum Kind::UInt8 CONSTANT ATOM CONJUNCTION DISJUNCTION

"""
    Formula

`kind` determines the meaningful fields: `signs` for a constant (`ANY_SIGN` is true, zero is false),
`polynomial` and `signs` for an atom, and `parts` otherwise.
"""
mutable struct Formula
    const kind::Kind
    const id::Int
    const variables::Variables
    const signs::Signs
    const polynomial::Poly
    const parts::Vector{Formula}
    negated::Union{Formula, Nothing}
end

const NO_PARTS = Formula[]

struct Interrupted <: Exception end

"""
    Exhausted(reason)

Thrown if a computation exceeds a size that this implementation supports.
"""
struct Exhausted <: Exception
    reason::String
end

Base.showerror(io::IO, e::Exhausted) = print(io, "too complex: ", e.reason)

"The key of the time limit of the current task in its task-local storage."
const DEADLINE_KEY = :real_arithmetic_deadline

"""
    poll_deadline()

Throw `Interrupted` if the current task has passed the deadline of its latest `Logic`. Called
by long polynomial computations, which do not know the `Logic`.
"""
function poll_deadline()
    storage = current_task().storage
    storage === nothing && return
    deadline = get(storage, DEADLINE_KEY, nothing)
    deadline isa Float64 && time() > deadline && throw(Interrupted())
    return
end

_set_deadline(deadline::Float64) = (task_local_storage(DEADLINE_KEY, deadline); nothing)

"Formula ids are unique across all `Logic` tables, so caches can never confuse formulas of different tables."
const FORMULA_COUNT = Threads.Atomic{Int}(0)
_next_id() = Threads.atomic_add!(FORMULA_COUNT, 1) + 1

Base.hash(f::Formula, h::UInt) = hash(f.id, h)
Base.:(==)(f::Formula, g::Formula) = f === g

"Largest number of formulas in the table of a `Logic`. They need a few gigabytes."
const MAX_FORMULAS = 5_000_000

"Number of formulas from which on `trim!` removes the unused ones."
const TRIM_FORMULAS = 200_000

"Largest number of entries of a cache. A cache that is full starts again, since every entry can be recomputed."
const MAX_CACHED = 200_000

"""
    Logic(; seconds=Inf)

The table of all formulas of a computation. Any operation throws `Interrupted` once
`seconds` have passed, and `Exhausted` if there are more than `MAX_FORMULAS` formulas.
"""
mutable struct Logic
    const atoms::Dict{Tuple{Poly, Signs}, Formula}
    const nodes::Dict{Tuple{Kind, Vector{Int}}, Formula}
    const factors::Dict{Poly, Vector{Tuple{Poly, Int}}}
    const forms::Dict{Poly, Tuple{Poly, Rat}}
    const eliminated::Dict{Tuple{Int, Int, Int}, Formula}
    deadline::Float64
    last_pause::Float64
    ticks::Int
    trim_at::Int
    const yes::Formula
    const no::Formula

    function Logic(; seconds::Real=Inf)
        yes = Formula(CONSTANT, _next_id(), Variables(0), ANY_SIGN, ZERO_POLY, NO_PARTS, nothing)
        no = Formula(CONSTANT, _next_id(), Variables(0), 0x00, ZERO_POLY, NO_PARTS, yes)
        yes.negated = no
        deadline = time() + seconds
        _set_deadline(deadline)
        return new(Dict(), Dict(), Dict(), Dict(), Dict(), deadline, time(), 0, TRIM_FORMULAS, yes, no)
    end
end

"Longest time in seconds without giving other tasks, such as the GUI, a chance to run."
const PAUSE_INTERVAL = 0.04

"Check the time limit. Called from all operations that can take long."
function checkpoint(logic::Logic)
    logic.ticks += 1
    logic.ticks & 0x3f == 0 || return
    now = time()
    now > logic.deadline && throw(Interrupted())
    # Polynomial computations check the deadline of the logic that last ran in this task
    _set_deadline(logic.deadline)
    if now - logic.last_pause > PAUSE_INTERVAL
        yield()
        logic.last_pause = time()
    end
    return
end

function _new_formula(logic::Logic, kind::Kind, variables, signs, polynomial, parts)::Formula
    length(logic.atoms) + length(logic.nodes) < MAX_FORMULAS ||
        throw(Exhausted("the computation needs more than $MAX_FORMULAS formulas"))
    return Formula(kind, _next_id(), variables, signs, polynomial, parts, nothing)
end

"The value of `f()`, which is computed once and stored in `cache` for `key`."
function _cached(f, cache::Dict, key)
    haskey(cache, key) && return cache[key]
    value = f()
    length(cache) < MAX_CACHED || empty!(cache)
    cache[key] = value
    return value
end

"""
    trim!(logic::Logic, live)

Remove all formulas from the table that do not occur in one of the formulas `live`, if the table
is large. Must not be called during an elimination, since equal formulas have to be the same object.
"""
function trim!(logic::Logic, live)
    length(logic.atoms) + length(logic.nodes) < logic.trim_at && return
    used = Set{Int}()
    pending = collect(Formula, live)
    while !isempty(pending)
        f = pop!(pending)
        f.id in used && continue
        push!(used, f.id)
        f.negated === nothing || push!(pending, f.negated)
        append!(pending, f.parts)
    end
    for table in (logic.atoms, logic.nodes)
        filter!(((_, f),) -> f.id in used, table)
    end
    foreach(empty!, (logic.factors, logic.forms, logic.eliminated))
    # Do not search again before the table has grown considerably
    logic.trim_at = max(TRIM_FORMULAS, 2 * (length(logic.atoms) + length(logic.nodes)))
    return
end

truth(logic::Logic, value::Bool)::Formula = value ? logic.yes : logic.no
istrue(f::Formula) = f.kind == CONSTANT && f.signs == ANY_SIGN
isfalse(f::Formula) = f.kind == CONSTANT && f.signs == 0x00
mentions(f::Formula, x::Int) = !iszero(f.variables & _bit(x))

"The factors of `p`, computed once."
_factors(logic::Logic, p::Poly) = _cached(() -> factors(p), logic.factors, p)

# An atom whose polynomial is a primitive factor
function _simple_atom(logic::Logic, p::Poly, signs::Signs)::Formula
    signs == ANY_SIGN && return logic.yes
    signs == 0x00 && return logic.no
    return get!(logic.atoms, (p, signs)) do
        _new_formula(logic, ATOM, p.variables, signs, p, NO_PARTS)
    end
end

"""
    atom(logic::Logic, p::Poly, signs::Signs)::Formula

The formula "the sign of `p` is in `signs`". It is stated in terms of the factors of `p`.
"""
function atom(logic::Logic, p::Poly, signs::Signs)::Formula
    p.variable == 0 && return truth(logic, !iszero(signs & _signs(_signum(p.value))))
    signs == ANY_SIGN && return logic.yes
    signs == 0x00 && return logic.no
    p, sign = primitive(p)
    sign < 0 && (signs = _flip(signs))
    parts = _factors(logic, p)
    length(parts) == 1 && last(parts[1]) == 1 && return _simple_atom(logic, first(parts[1]), signs)
    return _product_atom(logic, parts, 1, signs)
end

# Only two orientations of each suffix occur. Share them within this product.
function _product_atom(logic::Logic, parts, i::Int, signs::Signs,
                       cache=Dict{Tuple{Int, Signs}, Formula}())::Formula
    checkpoint(logic)
    return get!(cache, (i, signs)) do
        _expand_product(logic, parts, i, signs, cache)
    end
end

function _expand_product(logic::Logic, parts, i::Int, signs::Signs, cache)::Formula
    (signs == ANY_SIGN || signs == 0x00) && return truth(logic, signs != 0x00)
    p, n = parts[i]
    # The signs of p for which the rest of the product may have a given set of signs
    if i == length(parts)
        iseven(n) || return _simple_atom(logic, p, signs)
        nonzero = iszero(signs & POSITIVE) ? 0x00 : NONZERO
        return _simple_atom(logic, p, nonzero | (signs & ZERO))
    end
    signs == ZERO && return disjunction(logic, Formula[_simple_atom(logic, q, ZERO) for (q, _) in parts[i:end]])
    signs == NONZERO && return conjunction(logic, Formula[_simple_atom(logic, q, NONZERO) for (q, _) in parts[i:end]])
    rest = _product_atom(logic, parts, i + 1, signs, cache)
    weak = signs & ZERO
    iseven(n) && return weak == ZERO ?
        disjunction(logic, Formula[_simple_atom(logic, p, ZERO), rest]) :
        conjunction(logic, Formula[_simple_atom(logic, p, NONZERO), rest])
    flipped = _product_atom(logic, parts, i + 1, _flip(signs), cache)
    return disjunction(logic, Formula[
        conjunction(logic, Formula[_simple_atom(logic, p, POSITIVE | weak), rest]),
        conjunction(logic, Formula[_simple_atom(logic, p, NEGATIVE | weak), flipped])])
end

"""
    product_atom(logic::Logic, polynomials::Vector{Poly}, signs::Signs)::Formula

The formula "the sign of the product of `polynomials` is in `signs`", without multiplying them out.
"""
function product_atom(logic::Logic, polynomials::Vector{Poly}, signs::Signs)::Formula
    exponents = Dict{Poly, Int}()
    for p in polynomials
        if isconstant(p)
            sign = _signum(p.value)
            sign == 0 && return truth(logic, !iszero(signs & ZERO))
            sign < 0 && (signs = _flip(signs))
            continue
        end
        p, sign = primitive(p)
        sign < 0 && (signs = _flip(signs))
        for (q, n) in _factors(logic, p)
            exponents[q] = get(exponents, q, 0) + n
        end
    end
    isempty(exponents) && return truth(logic, !iszero(signs & POSITIVE))
    parts = sort!([(q, n) for (q, n) in exponents]; by=((q, n),) -> q.hash)
    length(parts) == 1 && last(parts[1]) == 1 && return _simple_atom(logic, first(parts[1]), signs)
    return _product_atom(logic, parts, 1, signs)
end

"The formula `p relation 0`, where the relation is one of `<`, `<=`, `==`, `!=`, `>=`, `>`."
function compare(logic::Logic, p::Poly, relation::Symbol)::Formula
    signs = relation == :< ? NEGATIVE : relation == :<= ? NONPOSITIVE : relation == :(==) ? ZERO :
            relation == :!= ? NONZERO : relation == :>= ? NONNEGATIVE : relation == :> ? POSITIVE :
            throw(ArgumentError("unknown relation $relation"))
    return atom(logic, p, signs)
end

function _combine(logic::Logic, kind::Kind, parts::Vector{Formula})::Formula
    neutral, absorbing = kind == CONJUNCTION ? (logic.yes, logic.no) : (logic.no, logic.yes)
    flat = Formula[]
    for f in parts
        f === absorbing && return absorbing
        f === neutral && continue
        f.kind == kind ? append!(flat, f.parts) : push!(flat, f)
    end
    isempty(flat) && return neutral
    length(flat) == 1 && return flat[1]
    # Merge atoms with the same polynomial
    sort!(flat; by=f -> f.id)
    unique!(flat)
    seen = Dict{Poly, Signs}()
    merged = false
    for f in flat
        f.kind == ATOM || continue
        old = get(seen, f.polynomial, nothing)
        merged |= old !== nothing
        seen[f.polynomial] = old === nothing ? f.signs : kind == CONJUNCTION ? old & f.signs : old | f.signs
    end
    if merged
        rest = filter(f -> f.kind != ATOM, flat)
        for (p, signs) in seen
            push!(rest, _simple_atom(logic, p, signs))
        end
        return _combine(logic, kind, rest)
    end
    for f in flat
        f.negated !== nothing && insorted(f.negated, flat; by=f -> f.id) && return absorbing
    end
    length(flat) == 1 && return flat[1]
    return get!(logic.nodes, (kind, Int[f.id for f in flat])) do
        _new_formula(logic, kind, reduce(|, f.variables for f in flat), 0x00, ZERO_POLY, flat)
    end
end

conjunction(logic::Logic, parts::Vector{Formula})::Formula = _combine(logic, CONJUNCTION, parts)
disjunction(logic::Logic, parts::Vector{Formula})::Formula = _combine(logic, DISJUNCTION, parts)
conjunction(logic::Logic, parts::Formula...)::Formula = conjunction(logic, collect(Formula, parts))
disjunction(logic::Logic, parts::Formula...)::Formula = disjunction(logic, collect(Formula, parts))

function negation(logic::Logic, f::Formula)::Formula
    f.negated === nothing || return f.negated::Formula
    result = f.kind == ATOM ? _simple_atom(logic, f.polynomial, _complement(f.signs)) :
        _combine(logic, f.kind == CONJUNCTION ? DISJUNCTION : CONJUNCTION, Formula[negation(logic, g) for g in f.parts])
    f.negated = result
    result.negated === nothing && (result.negated = f)
    return result
end

"Rebuild a formula from new atoms. `change` maps an atom to a formula."
function _map_atoms(change, logic::Logic, f::Formula, touched::Variables, cache::Dict{Int, Formula}=Dict{Int, Formula}())::Formula
    iszero(f.variables & touched) && return f
    return get!(cache, f.id) do
        checkpoint(logic)
        f.kind == ATOM && return change(f)
        parts = Formula[]
        absorbing = truth(logic, f.kind == DISJUNCTION)
        for g in f.parts
            part = _map_atoms(change, logic, g, touched, cache)
            part === absorbing && return absorbing
            push!(parts, part)
        end
        _combine(logic, f.kind, parts)
    end
end

"""
    homogenize(logic::Logic, f::Formula, xs, t::Int)::Formula

For `t > 0`, a formula over `(xs, t)` that is equivalent to `f` with every `x` in `xs`
replaced by `x / t`. Every atom is multiplied by a power of `t`.
"""
function homogenize(logic::Logic, f::Formula, xs, t::Int)::Formula
    set = reduce(|, (_bit(x) for x in xs); init=Variables(0))
    return _map_atoms(a -> atom(logic, homogenize(a.polynomial, set, t), a.signs), logic, f, set)
end

function substitute(logic::Logic, f::Formula, values::AbstractDict{Int, Poly})::Formula
    touched = reduce(|, (_bit(x) for x in keys(values)); init=Variables(0))
    return _map_atoms(g -> atom(logic, substitute(g.polynomial, values), g.signs), logic, f, touched)
end

"All atoms of a formula, each one once."
atoms(f::Formula)::Vector{Formula} = _atoms(f)

function _atoms(f::Formula)::Vector{Formula}
    result, seen = Formula[], Set{Int}()
    function visit(g)
        g.id in seen && return
        push!(seen, g.id)
        g.kind == ATOM ? push!(result, g) : foreach(visit, g.parts)
    end
    visit(f)
    return result
end

"The number of atoms and connectives of a formula, counting shared parts once."
function formula_size(f::Formula)::Int
    seen = Set{Int}()
    visit(g) = g.id in seen || (push!(seen, g.id); foreach(visit, g.parts))
    visit(f)
    return length(seen)
end

function Base.show(io::IO, p::Poly)
    p.variable == 0 && return print(io, p.value)
    terms = String[]
    for (i, c) in enumerate(p.coefficients)
        iszero(c) && continue
        power = i == 1 ? "" : i == 2 ? "x$(p.variable)" : "x$(p.variable)^$(i-1)"
        push!(terms, i == 1 ? string(c) : isone(c) ? power : isconstant(c) ? "$c*$power" : "($c)*$power")
    end
    print(io, join(terms, " + "))
end

const SIGN_NAMES = Dict(NEGATIVE => "< 0", NONPOSITIVE => "<= 0", ZERO => "= 0",
                        NONZERO => "!= 0", NONNEGATIVE => ">= 0", POSITIVE => "> 0")

function Base.show(io::IO, f::Formula)
    f.kind == CONSTANT && return print(io, istrue(f))
    f.kind == ATOM && return print(io, f.polynomial, " ", SIGN_NAMES[f.signs])
    print(io, "(", join(string.(f.parts), f.kind == CONJUNCTION ? " && " : " || "), ")")
end
