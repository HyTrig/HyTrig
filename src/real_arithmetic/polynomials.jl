"""
    polynomials.jl

Polynomials with exact integer coefficients in recursive form. A polynomial is a constant
or a list of coefficients in its highest variable, which are polynomials in lower ones.
The form is unique, so equal polynomials have equal fields.

# Types:
- `Poly`: An immutable polynomial.

# Functions:
- `constant(c)`, `variable(i)`: Basic polynomials.
- `degree(p, x)`, `coefficients(p, x)`, `from_coefficients(cs, x)`: View `p` as polynomial in `x`.
- `substitute(p, values)`: Replace variables by polynomials.
- `primitive(p)`: Remove the common factor of all coefficients and make `p` start positive.
- `common_divisor(p, q)`, `exact_quotient(p, q)`: Division without remainder.
- `factors(p)`: Factors with multiplicity. The sign of `p` is determined by their signs.

# Authors:
-
"""

const Variables = UInt128
const MAX_VARIABLES = 128

"""
    Poly

`variable` is the highest variable, or 0 for the constant `value`. `variables` is the set
of all variables as bits.
"""
struct Poly
    variable::Int
    value::ExactInt
    coefficients::Vector{Poly}
    variables::Variables
    hash::UInt
end

const NO_COEFFICIENTS = Poly[]

constant(c::ExactInt) = Poly(0, c, NO_COEFFICIENTS, Variables(0), hash(c, 0x5bd1e995 % UInt))
constant(c::Integer) = constant(ExactInt(c))
const ZERO_POLY = constant(0)
const ONE_POLY = constant(1)

_bit(x::Int)::Variables = Variables(1) << (x - 1)

"Build a polynomial from its coefficients in `x`, which must all be in variables below `x`."
function _build(x::Int, cs::Vector{Poly})::Poly
    n = length(cs)
    while n > 0 && iszero(cs[n])
        n -= 1
    end
    n == 0 && return ZERO_POLY
    n == 1 && return cs[1]
    n <= MAX_DEGREE + 1 || throw(Exhausted("polynomial degree exceeds $MAX_DEGREE"))
    n < length(cs) && (cs = cs[1:n])
    h = hash(x, 0x9e3779b9 % UInt)
    variables = _bit(x)
    for c in cs
        h = hash(c.hash, h)
        variables |= c.variables
    end
    return Poly(x, ExactInt(0), cs, variables, h)
end

function variable(x::Int)::Poly
    1 <= x <= MAX_VARIABLES || throw(ArgumentError("more than $MAX_VARIABLES variables are not supported"))
    return _build(x, [ZERO_POLY, ONE_POLY])
end

isconstant(p::Poly) = p.variable == 0
constant_value(p::Poly)::ExactInt = p.value
Base.iszero(p::Poly) = p.variable == 0 && iszero(p.value)
Base.isone(p::Poly) = p.variable == 0 && isone(p.value)
Base.hash(p::Poly, h::UInt) = hash(p.hash, h)
mentions(p::Poly, x::Int) = !iszero(p.variables & _bit(x))

function Base.:(==)(p::Poly, q::Poly)
    p.hash == q.hash && p.variable == q.variable || return false
    p.variable == 0 && return p.value == q.value
    p.coefficients === q.coefficients && return true
    return p.coefficients == q.coefficients
end

function Base.:+(p::Poly, q::Poly)::Poly
    iszero(p) && return q
    iszero(q) && return p
    p.variable < q.variable && ((p, q) = (q, p))
    p.variable == 0 && return constant(p.value + q.value)
    if p.variable > q.variable
        cs = copy(p.coefficients)
        cs[1] += q
        return _build(p.variable, cs)
    end
    a, b = p.coefficients, q.coefficients
    n = max(length(a), length(b))
    return _build(p.variable, Poly[i > length(a) ? b[i] : i > length(b) ? a[i] : a[i] + b[i] for i in 1:n])
end

# The representation is dense in each variable. Bound both the length of
# an individual coefficient vector and work across all recursive products.
const MAX_DEGREE = 10_000
const MAX_PRODUCT_WORK = 1_000_000

@inline function _charge_product!(remaining, amount)
    before = remaining[]
    remaining[] -= amount
    remaining[] >= 0 || throw(Exhausted("polynomial product exceeds $MAX_PRODUCT_WORK coefficient operations"))
    (amount >= 256 || before >> 10 != remaining[] >> 10) && poll_deadline()
    return
end

function scale(p::Poly, c::ExactInt, remaining=Ref(MAX_PRODUCT_WORK))::Poly
    iszero(c) && return ZERO_POLY
    isone(c) && return p
    p.variable == 0 && return constant(p.value * c)
    _charge_product!(remaining, length(p.coefficients))
    return _build(p.variable, Poly[scale(q, c, remaining) for q in p.coefficients])
end

Base.:-(p::Poly) = scale(p, ExactInt(-1))
Base.:-(p::Poly, q::Poly) = p + (-q)

Base.:*(p::Poly, q::Poly) = _multiply(p, q, Ref(MAX_PRODUCT_WORK))

function _multiply(p::Poly, q::Poly, remaining::Base.RefValue{Int})::Poly
    p.variable < q.variable && ((p, q) = (q, p))
    q.variable == 0 && return scale(p, q.value, remaining)
    a, b = p.coefficients, q.coefficients
    n = length(a) + (p.variable == q.variable ? length(b) - 1 : 0)
    n <= MAX_DEGREE + 1 || throw(Exhausted("polynomial degree exceeds $MAX_DEGREE"))
    _charge_product!(remaining, n)
    if p.variable > q.variable
        return _build(p.variable, Poly[_multiply(c, q, remaining) for c in a])
    end
    cs = fill(ZERO_POLY, n)
    for i in eachindex(a)
        iszero(a[i]) && continue
        _charge_product!(remaining, length(b))
        for j in eachindex(b)
            iszero(b[j]) || (cs[i+j-1] += _multiply(a[i], b[j], remaining))
        end
    end
    return _build(p.variable, cs)
end

function Base.:^(p::Poly, n::Integer)
    n == 0 && return ONE_POLY
    if !isconstant(p) && n > div(MAX_DEGREE, length(p.coefficients) - 1)
        throw(Exhausted("polynomial degree exceeds $MAX_DEGREE"))
    end
    return Base.power_by_squaring(p, n)
end
Base.copy(p::Poly) = p
Base.one(::Type{Poly}) = ONE_POLY
Base.one(::Poly) = ONE_POLY

"""
    coefficients(p::Poly, x::Int)::Vector{Poly}

The coefficients of `p` as polynomial in `x`, starting with the constant one. The result must
not be modified.
"""
function coefficients(p::Poly, x::Int)::Vector{Poly}
    mentions(p, x) || return Poly[p]
    p.variable == x && return p.coefficients
    parts = Vector{Poly}[coefficients(c, x) for c in p.coefficients]
    return Poly[_build(p.variable, Poly[get(part, i, ZERO_POLY) for part in parts]) for i in 1:maximum(length, parts)]
end

function degree(p::Poly, x::Int)::Int
    mentions(p, x) || return 0
    p.variable == x && return length(p.coefficients) - 1
    return maximum(c -> degree(c, x), p.coefficients)
end

"The polynomial with the given coefficients in `x`. Coefficients may contain any other variable."
function from_coefficients(cs::Vector{Poly}, x::Int)::Poly
    all(c -> c.variable < x, cs) && return _build(x, copy(cs))
    result = ZERO_POLY
    power = variable(x)
    for c in Iterators.reverse(cs)
        result = result * power + c
    end
    return result
end

derivative(p::Poly, x::Int) =
    from_coefficients(Poly[scale(c, ExactInt(i)) for (i, c) in enumerate(Iterators.drop(coefficients(p, x), 1))], x)

"""
    substitute(p::Poly, values::AbstractDict{Int, Poly})::Poly

Replace variables by polynomials, all at the same time.
"""
function substitute(p::Poly, values::AbstractDict{Int, Poly})::Poly
    p.variable == 0 && return p
    any(x -> mentions(p, x), keys(values)) || return p
    x = get(() -> variable(p.variable), values, p.variable)
    result = ZERO_POLY
    for c in Iterators.reverse(p.coefficients)
        result = result * x + substitute(c, values)
    end
    return result
end

"The nonnegative greatest common divisor of all integers in `p`."
function _integer_content(p::Poly, g::ExactInt=ExactInt(0))::ExactInt
    p.variable == 0 && return gcd(g, p.value)
    for c in p.coefficients
        g = _integer_content(c, g)
        isone(g) && return g
    end
    return g
end

"The sign of the coefficient that is reached by following the highest powers."
function _leading_sign(p::Poly)::Int
    while p.variable != 0
        p = p.coefficients[end]
    end
    return _signum(p.value)
end

_divide(p::Poly, c::ExactInt)::Poly = p.variable == 0 ? constant(div(p.value, c)) :
    _build(p.variable, Poly[_divide(q, c) for q in p.coefficients])

"""
    primitive(p::Poly)::Tuple{Poly, Int}

Divide `p` by the common divisor of its integers, with the sign that makes the leading one
positive. Returns this sign as well. The zero polynomial is returned with sign 0.
"""
function primitive(p::Poly)::Tuple{Poly, Int}
    sign = _leading_sign(p)
    sign == 0 && return p, 0
    content = _integer_content(p)
    sign < 0 && (content = -content)
    return isone(content) ? p : _divide(p, content), sign
end

"""
    exact_quotient(p::Poly, q::Poly)::Union{Poly, Nothing}

The quotient `p / q` if it is a polynomial with integer coefficients, otherwise `nothing`.
"""
function exact_quotient(p::Poly, q::Poly)::Union{Poly, Nothing}
    iszero(p) && return p
    if q.variable == 0
        isone(q.value) && return p
        iszero(rem(_integer_content(p), q.value)) || return nothing
        return _divide(p, q.value)
    end
    p.variable < q.variable && return nothing
    if p.variable > q.variable
        cs = Poly[]
        for c in p.coefficients
            quotient = exact_quotient(c, q)
            quotient === nothing && return nothing
            push!(cs, quotient)
        end
        return _build(p.variable, cs)
    end
    rest = copy(p.coefficients)
    divisor = q.coefficients
    n = length(rest) - length(divisor)
    n < 0 && return nothing
    result = fill(ZERO_POLY, n + 1)
    for i in n:-1:0
        poll_deadline()
        iszero(rest[i+length(divisor)]) && continue
        quotient = exact_quotient(rest[i+length(divisor)], divisor[end])
        quotient === nothing && return nothing
        result[i+1] = quotient
        for j in eachindex(divisor)
            rest[i+j] -= quotient * divisor[j]
        end
    end
    all(iszero, rest) || return nothing
    return _build(p.variable, result)
end

"The remainder of `lc(q)^k * p` divided by `q` in the variable `x`, with the exponent `k`."
function pseudo_remainder(p::Poly, q::Poly, x::Int)::Tuple{Poly, Int}
    divisor = coefficients(q, x)
    m = length(divisor)
    rest = copy(coefficients(p, x))
    k = 0
    while length(rest) >= m
        poll_deadline()
        lead = pop!(rest)
        if !iszero(lead)
            for i in eachindex(rest)
                rest[i] *= divisor[m]
            end
            shift = length(rest) - (m - 1)
            for j in 1:m-1
                rest[shift+j] -= lead * divisor[j]
            end
            k += 1
        end
    end
    return isempty(rest) ? ZERO_POLY : from_coefficients(rest, x), k
end

const TEST_PRIME = 2147483647

# A value of `p` modulo a prime, at a fixed pseudorandom point
function _modular_value(p::Poly)::Int64
    p.variable == 0 && return Int64(mod(p.value, ExactInt(TEST_PRIME)))
    x = mod(hash(p.variable) % Int64, TEST_PRIME)
    result = 0
    for c in Iterators.reverse(p.coefficients)
        result = mod(result * x + _modular_value(c), TEST_PRIME)
    end
    return result
end

# Whether p and q in the same highest variable have no common factor in that variable. This is
# certain if the images at a point modulo a prime are coprime and keep a degree.
function _surely_coprime(p::Poly, q::Poly)::Bool
    a = Int64[_modular_value(c) for c in p.coefficients]
    b = Int64[_modular_value(c) for c in q.coefficients]
    iszero(a[end]) && iszero(b[end]) && return false
    trim!(v) = (while !isempty(v) && iszero(v[end]); pop!(v); end; v)
    trim!(a); trim!(b)
    while !isempty(b)
        length(a) < length(b) && ((a, b) = (b, a))
        isempty(b) && break
        inverse = invmod(b[end], TEST_PRIME)
        while length(a) >= length(b)
            quotient = mod(a[end] * inverse, TEST_PRIME)
            shift = length(a) - length(b)
            for i in eachindex(b)
                a[shift+i] = mod(a[shift+i] - quotient * b[i], TEST_PRIME)
            end
            trim!(a)
        end
        a, b = b, a
    end
    return length(a) == 1
end

"The common divisor of all coefficients of `p` in its highest variable."
function _content(p::Poly)::Poly
    g = ZERO_POLY
    for c in sort(p.coefficients; by=c -> c.variable)
        g = common_divisor(g, c)
        isone(g) && return g
    end
    return g
end

"""
    homogenize(p::Poly, xs::Variables, t::Int)::Poly

`t^D p(x / t)`, where the variables in `xs` are divided by `t` and `D` is the total degree
of `p` in them. `t` must not occur in `p`.
"""
function homogenize(p::Poly, xs::Variables, t::Int)::Poly
    mentions(p, t) && throw(ArgumentError("the variable x$t occurs in the polynomial"))
    parts = _homogeneous_parts(p, xs)
    top = maximum(keys(parts))
    result = ZERO_POLY
    for (k, part) in parts
        result += part * variable(t)^(top - k)
    end
    return result
end

# The parts of p of each total degree in xs
function _homogeneous_parts(p::Poly, xs::Variables)::Dict{Int, Poly}
    iszero(p.variables & xs) && return Dict(0 => p)
    inside = !iszero(_bit(p.variable) & xs)
    result = Dict{Int, Poly}()
    for (j, c) in enumerate(p.coefficients)
        iszero(c) && continue
        power = variable(p.variable)^(j - 1)
        for (k, part) in _homogeneous_parts(c, xs)
            key = inside ? k + j - 1 : k
            result[key] = get(result, key, ZERO_POLY) + part * power
        end
    end
    return result
end

"""
    common_divisor(p::Poly, q::Poly)::Poly

The greatest common divisor of two polynomials up to a rational factor, in primitive form.
"""
function common_divisor(p::Poly, q::Poly)::Poly
    iszero(p) && return iszero(q) ? q : first(primitive(q))
    iszero(q) && return first(primitive(p))
    p.variable < q.variable && ((p, q) = (q, p))
    q.variable == 0 && return ONE_POLY
    p == q && return first(primitive(p))
    p.variable > q.variable && return common_divisor(_content(p), q)
    x = p.variable
    a, b = _content(p), _content(q)
    content = common_divisor(a, b)
    _surely_coprime(p, q) && return content
    p = first(primitive(exact_quotient(first(primitive(p)), a)::Poly))
    q = first(primitive(exact_quotient(first(primitive(q)), b)::Poly))
    degree(p, x) < degree(q, x) && ((p, q) = (q, p))
    while true
        poll_deadline()
        rest, _ = pseudo_remainder(p, q, x)
        iszero(rest) && return first(primitive(content * q))
        rest.variable < x && return content
        rest = first(primitive(rest))
        p, q = q, first(primitive(exact_quotient(rest, _content(rest))::Poly))
    end
end

"A polynomial whose square is `p`, or `nothing`."
function _square_root(p::Poly)::Union{Poly, Nothing}
    if p.variable == 0
        root = _exact_sqrt(p.value)
        return root === nothing ? nothing : constant(root)
    end
    cs = p.coefficients
    isodd(length(cs)) || return nothing
    n = length(cs) ÷ 2
    lead = _square_root(cs[end])
    lead === nothing && return nothing
    root = fill(ZERO_POLY, n + 1)
    root[end] = lead
    for i in n-1:-1:0
        rest = cs[n+i+1]
        for j in i+1:n-1
            rest -= root[j+1] * root[n+i-j+1]
        end
        quotient = exact_quotient(rest, scale(lead, ExactInt(2)))
        quotient === nothing && return nothing
        root[i+1] = quotient
    end
    result = _build(p.variable, root)
    return result * result == p ? result : nothing
end

_variables(set::Variables) = [x for x in 1:(MAX_VARIABLES - leading_zeros(set)) if !iszero(set & _bit(x))]

"""
    factors(p::Poly)::Vector{Tuple{Poly, Int}}

Primitive polynomials and exponents whose product is `p` up to a positive or negative integer.
The factors have no multiple roots. They are irreducible if they are linear in some variable or
quadratic, and possibly reducible otherwise.
"""
function factors(p::Poly)::Vector{Tuple{Poly, Int}}
    result = Dict{Poly, Int}()
    _factor!(result, first(primitive(p)), 1)
    return sort!([(q, n) for (q, n) in result]; by=((q, n),) -> q.hash)
end

function _factor!(result::Dict{Poly, Int}, p::Poly, n::Int)
    p.variable == 0 && return
    poll_deadline()
    xs = _variables(p.variables)
    degrees = [degree(p, x) for x in xs]
    # Remove the factors that do not contain a chosen variable
    i = argmin(degrees)
    x = xs[i]
    cs = coefficients(p, x)
    content = foldl(common_divisor, cs; init=ZERO_POLY)
    if !isconstant(content)
        _factor!(result, content, n)
        return _factor!(result, first(primitive(exact_quotient(p, content)::Poly)), n)
    end
    degrees[i] == 1 && return (result[p] = get(result, p, 0) + n; nothing)
    if iszero(cs[1])
        _factor!(result, variable(x), n)
        return _factor!(result, from_coefficients(cs[2:end], x), n)
    end
    repeated = common_divisor(p, derivative(p, x))
    if !isconstant(repeated)
        _factor!(result, repeated, n)
        return _factor!(result, first(primitive(exact_quotient(p, repeated)::Poly)), n)
    end
    for (x, d) in zip(xs, degrees)
        d == 2 || continue
        c, b, a = coefficients(p, x)
        content = common_divisor(common_divisor(a, b), c)
        if !isconstant(content)
            _factor!(result, content, n)
            return _factor!(result, first(primitive(exact_quotient(p, content)::Poly)), n)
        end
        root = _square_root(b * b - scale(a * c, ExactInt(4)))
        root === nothing && return (result[p] = get(result, p, 0) + n; nothing)
        q = common_divisor(p, scale(a, ExactInt(2)) * variable(x) + b - root)
        _factor!(result, q, n)
        return _factor!(result, first(primitive(exact_quotient(p, q)::Poly)), n)
    end
    result[p] = get(result, p, 0) + n
    return
end

"The value of a polynomial in at most one variable at `point`."
function evaluate(p::Poly, point::Rat)::Rat
    result = zero(Rat)
    p.variable == 0 && return Rat(p.value)
    for c in Iterators.reverse(p.coefficients)
        result = result * point + c.value
    end
    return result
end
