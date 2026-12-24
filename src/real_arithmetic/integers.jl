"""
    integers.jl

Exact integers. Almost all coefficients fit into a machine word, so `ExactInt` only
allocates a `BigInt` if a result overflows. `Rat` is the matching rational type.

# Types:
- `ExactInt`: An integer without size limit.
- `Rat`: A rational number of exact integers.

# Authors:
-
"""

"""
    ExactInt(x::Integer)

An integer without size limit. `big` is `nothing` exactly if the value fits into `small`,
so equal numbers have equal fields.
"""
struct ExactInt <: Integer
    small::Int64
    big::Union{Nothing, BigInt}

    ExactInt(x::Int64) = new(x, nothing)
    ExactInt(x::BigInt) = typemin(Int64) <= x <= typemax(Int64) ? new(Int64(x), nothing) : new(0, x)
end

const Rat = Rational{ExactInt}

ExactInt(x::ExactInt) = x
ExactInt(x::Bool) = ExactInt(Int64(x))
ExactInt(x::Integer) = ExactInt(BigInt(x))
_issmall(x::ExactInt) = x.big === nothing
Base.BigInt(x::ExactInt) = _issmall(x) ? BigInt(x.small) : x.big::BigInt
Base.convert(::Type{BigInt}, x::ExactInt) = BigInt(x)
Base.convert(::Type{ExactInt}, x::ExactInt) = x
Base.convert(::Type{ExactInt}, x::Integer) = ExactInt(x)
Base.promote_rule(::Type{ExactInt}, ::Type{<:Integer}) = ExactInt
Base.Int64(x::ExactInt) = _issmall(x) ? x.small : throw(InexactError(:Int64, Int64, x.big))
Base.show(io::IO, x::ExactInt) = show(io, BigInt(x))
Base.string(x::ExactInt) = string(BigInt(x))
Base.hash(x::ExactInt, h::UInt) = _issmall(x) ? hash(x.small, h) : hash(x.big, h)

for (op, overflow) in ((:+, :add_with_overflow), (:-, :sub_with_overflow), (:*, :mul_with_overflow))
    @eval function Base.$op(x::ExactInt, y::ExactInt)
        if _issmall(x) && _issmall(y)
            value, failed = Base.Checked.$overflow(x.small, y.small)
            failed || return ExactInt(value)
        end
        return ExactInt($op(BigInt(x), BigInt(y)))
    end
end
Base.checked_add(x::ExactInt, y::ExactInt) = x + y
Base.checked_sub(x::ExactInt, y::ExactInt) = x - y
Base.checked_mul(x::ExactInt, y::ExactInt) = x * y
Base.checked_neg(x::ExactInt) = -x
Base.checked_abs(x::ExactInt) = abs(x)
Base.:-(x::ExactInt) = ExactInt(0) - x
Base.abs(x::ExactInt) = signbit(x) ? -x : x

_negative(x::ExactInt) = _issmall(x) ? x.small < 0 : signbit(x.big::BigInt)
Base.signbit(x::ExactInt) = _negative(x)
Base.sign(x::ExactInt) = ExactInt(_signum(x))
Base.iszero(x::ExactInt) = _issmall(x) && x.small == 0
Base.isone(x::ExactInt) = _issmall(x) && x.small == 1
Base.iseven(x::ExactInt) = iseven(_issmall(x) ? x.small : x.big::BigInt)
Base.zero(::Type{ExactInt}) = ExactInt(0)
Base.one(::Type{ExactInt}) = ExactInt(1)

"The sign of a number as `-1`, `0` or `1`."
_signum(x::ExactInt)::Int = iszero(x) ? 0 : _negative(x) ? -1 : 1
_signum(x::Rat)::Int = _signum(numerator(x))

for op in (:(==), :<, :<=)
    @eval Base.$op(x::ExactInt, y::ExactInt) =
        _issmall(x) && _issmall(y) ? $op(x.small, y.small) : $op(BigInt(x), BigInt(y))
end

for op in (:div, :rem, :fld, :mod)
    @eval function Base.$op(x::ExactInt, y::ExactInt)
        # typemin ÷ -1 is the only quotient that overflows
        _issmall(x) && _issmall(y) && y.small != -1 && return ExactInt($op(x.small, y.small))
        return ExactInt($op(BigInt(x), BigInt(y)))
    end
end
Base.divrem(x::ExactInt, y::ExactInt) = (div(x, y), rem(x, y))

function Base.gcd(x::ExactInt, y::ExactInt)
    if _issmall(x) && _issmall(y) && x.small != typemin(Int64) && y.small != typemin(Int64)
        return ExactInt(gcd(x.small, y.small))
    end
    return ExactInt(gcd(BigInt(x), BigInt(y)))
end
Base.lcm(x::ExactInt, y::ExactInt) = iszero(x) || iszero(y) ? ExactInt(0) : abs(div(x, gcd(x, y)) * y)

# Equal to the definition in Base for bounded integers, without its conversions
Base.divgcd(x::ExactInt, y::ExactInt) = (g = gcd(x, y); isone(g) ? (x, y) : (div(x, g), div(y, g)))
Base.:(==)(x::Rat, y::Rat) = numerator(x) == numerator(y) && denominator(x) == denominator(y)
Base.:<(x::Rat, y::Rat) = numerator(x) * denominator(y) < numerator(y) * denominator(x)
Base.:<=(x::Rat, y::Rat) = numerator(x) * denominator(y) <= numerator(y) * denominator(x)

"The integer square root of `x` if `x` is a square, otherwise `nothing`."
function _exact_sqrt(x::ExactInt)::Union{ExactInt, Nothing}
    _negative(x) && return nothing
    root = isqrt(BigInt(x))
    return root^2 == BigInt(x) ? ExactInt(root) : nothing
end

# ExactInt never overflows, so it is its own wider type
Base.widen(::Type{ExactInt}) = ExactInt
Base.widemul(x::ExactInt, y::ExactInt) = x * y
Base.typemin(::Type{ExactInt}) = throw(ArgumentError("ExactInt has no minimum"))
Base.typemax(::Type{ExactInt}) = throw(ArgumentError("ExactInt has no maximum"))
