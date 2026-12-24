"""
    enclosures.jl

Interval arithmetic for expressions along a flow. An `Enclosure` bounds the value of an
expression and of its time derivative on a whole time interval. This is how
`time_to_trigger.jl` proves that a condition does not change between two instants, instead
of testing some instants in between.

Bounds are computed in `Float64` without directed rounding, since the trajectory is only
known up to the much larger tolerance of the solver.

# Types:
- `Enclosure`: Bounds of a value and of its time derivative.

# Constants:
- `EnclosureFn`: Type of an expression compiled for enclosures.

# Functions:
- `compile_enclosures(exprs, var_index)::Vector{EnclosureFn}`: Compile expressions for enclosures.

# Authors:
-
"""

"""
    Enclosure(low, high, slope_low, slope_high)

Bounds of a value and of its time derivative on a time interval. Bounds that are not a
number, e.g. of `1 / x` around `x = 0`, are replaced by infinite ones.
"""
struct Enclosure <: Real
    low::Float64
    high::Float64
    slope_low::Float64
    slope_high::Float64

    function Enclosure(low, high, slope_low, slope_high)
        if isnan(low) || isnan(high)
            low, high, slope_low, slope_high = -Inf, Inf, -Inf, Inf
        elseif isnan(slope_low) || isnan(slope_high)
            slope_low, slope_high = -Inf, Inf
        end
        return new(low, high, slope_low, slope_high)
    end
end

const UNBOUNDED = Enclosure(-Inf, Inf, -Inf, Inf)

Enclosure(x::Real) = Enclosure(x, x, 0.0, 0.0)
Enclosure(x::Enclosure) = x
Base.convert(::Type{Enclosure}, x::Real) = Enclosure(x)
Base.convert(::Type{Enclosure}, x::Enclosure) = x
Base.promote_rule(::Type{Enclosure}, ::Type{<:Real}) = Enclosure

_is_fixed(x::Enclosure) = x.low == x.high && x.slope_low == x.slope_high == 0.0

# Products of bounds, where zero times infinity is zero
_product(a::Float64, b::Float64) = iszero(a) || iszero(b) ? 0.0 : a * b
_interval_product(a, b, c, d) = extrema((_product(a, c), _product(a, d), _product(b, c), _product(b, d)))

"The enclosure with values in `[low, high]` whose derivative is the one of `x` times a factor in `[a, b]`."
_chain(low, high, x::Enclosure, a, b) = Enclosure(low, high, _interval_product(a, b, x.slope_low, x.slope_high)...)

Base.:+(x::Enclosure, y::Enclosure) =
    Enclosure(x.low + y.low, x.high + y.high, x.slope_low + y.slope_low, x.slope_high + y.slope_high)
Base.:-(x::Enclosure) = Enclosure(-x.high, -x.low, -x.slope_high, -x.slope_low)
Base.:-(x::Enclosure, y::Enclosure) = x + (-y)

function Base.:*(x::Enclosure, y::Enclosure)
    a, b = _interval_product(x.slope_low, x.slope_high, y.low, y.high)
    c, d = _interval_product(x.low, x.high, y.slope_low, y.slope_high)
    return Enclosure(_interval_product(x.low, x.high, y.low, y.high)..., a + c, b + d)
end

function Base.inv(x::Enclosure)
    x.low <= 0 <= x.high && return UNBOUNDED
    low, high = 1 / x.high, 1 / x.low
    a, b = extrema((low^2, high^2))
    return _chain(low, high, x, -b, -a)
end
Base.:/(x::Enclosure, y::Enclosure) = x * inv(y)

"`x^n` for an integer `n`."
function _power(x::Enclosure, n::Int)
    n == 0 && return Enclosure(1.0)
    n < 0 && return inv(_power(x, -n))
    a, b = x.low^n, x.high^n
    low, high = isodd(n) ? (a, b) : x.low <= 0 <= x.high ? (0.0, max(a, b)) : minmax(a, b)
    # The derivative n x^(n-1) is monotone for even n, and otherwise smallest next to zero
    c, d = n * x.low^(n - 1), n * x.high^(n - 1)
    lowest, highest = iseven(n) ? (c, d) : n > 1 && x.low <= 0 <= x.high ? (0.0, max(c, d)) : minmax(c, d)
    return _chain(low, high, x, lowest, highest)
end

function Base.:^(x::Enclosure, y::Enclosure)
    if _is_fixed(y)
        p = y.low
        isinteger(p) && abs(p) <= 2^20 && return _power(x, Int(p))
        x.low < 0 && return UNBOUNDED
        x.low == 0 && p < 0 && return UNBOUNDED
        return _chain(minmax(x.low^p, x.high^p)..., x, minmax(p * x.low^(p - 1), p * x.high^(p - 1))...)
    end
    x.low > 0 || return UNBOUNDED
    return exp(y * log(x))
end

Base.log(x::Enclosure) = x.low > 0 ? _chain(log(x.low), log(x.high), x, 1 / x.high, 1 / x.low) : UNBOUNDED
Base.exp(x::Enclosure) = _chain(exp(x.low), exp(x.high), x, exp(x.low), exp(x.high))

function Base.abs(x::Enclosure)
    x.low >= 0 && return x
    x.high <= 0 && return -x
    slope = max(abs(x.slope_low), abs(x.slope_high))
    return Enclosure(0.0, max(-x.low, x.high), -slope, slope)
end

# The hull of the derivatives if either argument can be the smaller or larger one
_either(low, high, x, y) = Enclosure(low, high, min(x.slope_low, y.slope_low), max(x.slope_high, y.slope_high))

function Base.min(x::Enclosure, y::Enclosure)
    x.high < y.low && return x
    y.high < x.low && return y
    return _either(min(x.low, y.low), min(x.high, y.high), x, y)
end

function Base.max(x::Enclosure, y::Enclosure)
    x.high < y.low && return y
    y.high < x.low && return x
    return _either(max(x.low, y.low), max(x.high, y.high), x, y)
end

"Whether `[low, high]` contains `offset + k * period` for an integer `k`."
_contains(low, high, offset, period) = ceil((low - offset) / period) <= floor((high - offset) / period)

_cosine_range(low, high) = isfinite(low) && isfinite(high) ?
    (_contains(low, high, Float64(π), 2π) ? -1.0 : min(cos(low), cos(high)),
     _contains(low, high, 0.0, 2π) ? 1.0 : max(cos(low), cos(high))) : (-1.0, 1.0)
_sine_range(low, high) = _cosine_range(low - π / 2, high - π / 2)

Base.sin(x::Enclosure) = _chain(_sine_range(x.low, x.high)..., x, _cosine_range(x.low, x.high)...)
function Base.cos(x::Enclosure)
    low, high = _sine_range(x.low, x.high)
    return _chain(_cosine_range(x.low, x.high)..., x, -high, -low)
end
Base.tan(x::Enclosure) = sin(x) / cos(x)
Base.cot(x::Enclosure) = cos(x) / sin(x)

function Base.rem(x::Enclosure, y::Enclosure)
    if !(y.low <= 0 <= y.high)
        ratio = x / y
        quotient = trunc(ratio.low)
        if isfinite(quotient) && quotient == trunc(ratio.high)
            return x - Enclosure(quotient) * y
        end
    end
    largest = max(abs(y.low), abs(y.high))
    return Enclosure(-largest, largest, -Inf, Inf)
end

"""
    EnclosureFn

An expression compiled for enclosures, with one enclosure per variable in valuation order.
See `FullFn` for why it is wrapped.
"""
const EnclosureFn = FunctionWrapper{Enclosure, Tuple{Vector{Enclosure}}}

"""
    compile_enclosures(exprs, var_index)::Vector{EnclosureFn}

Compile expressions into functions from the enclosures of all variables to an enclosure.
"""
function compile_enclosures(exprs, var_index)::Vector{EnclosureFn}
    return EnclosureFn[EnclosureFn(_enclosure_wrapper(compile_generic_expression(e, var_index))) for e in exprs]
end

_enclosure_wrapper(f) = values::Vector{Enclosure} -> convert(Enclosure, f(values))
