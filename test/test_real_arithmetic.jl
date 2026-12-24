module TestRealArithmetic
using Test, Random
include("../src/real_arithmetic/real_arithmetic.jl")
using .RealArithmetic
const R = RealArithmetic

x, y, z = variable(1), variable(2), variable(3)
rat(n, d=1) = Rat(ExactInt(n), ExactInt(d))
value(logic, f, values...) = istrue(specialize(logic, f, Dict{Int, Rat}(values...)))

@testset "Exact integers" begin
    big = ExactInt(typemax(Int64)) + ExactInt(1)
    @test big == ExactInt(BigInt(typemax(Int64)) + 1) && big - ExactInt(1) == ExactInt(typemax(Int64))
    @test ExactInt(typemin(Int64)) * ExactInt(-1) == ExactInt(-BigInt(typemin(Int64)))
    @test div(ExactInt(typemin(Int64)), ExactInt(-1)) == ExactInt(-BigInt(typemin(Int64)))
    @test rat(1, 3) + rat(1, 6) == rat(1, 2) && rat(-2, 4) == rat(-1, 2)
    @test R._exact_sqrt(ExactInt(BigInt(10)^40)) == ExactInt(BigInt(10)^20) && R._exact_sqrt(ExactInt(2)) === nothing
end

@testset "Polynomials" begin
    @test (x + constant(1))^2 == x * x + R.scale(x, ExactInt(2)) + constant(1)
    @test substitute((x + y)^2, Dict(2 => -x)) == constant(0)
    @test degree(x^3 * y + y, 1) == 3 && R.coefficients(x^2 * y + y, 1) == [y, constant(0), y]
    @test Set(first.(R.factors(x * x - constant(1)))) == Set([x - constant(1), x + constant(1)])
    factor, multiplicity = only(R.factors((x - y)^2 * constant(6)))
    @test multiplicity == 2 && (factor == x - y || factor == y - x)
    common = R.common_divisor((x + constant(1)) * (x - constant(2)) * y, (x + constant(1)) * (x + y))
    @test common == x + constant(1) || common == -x - constant(1)
    @test R.exact_quotient(x * x - y * y, x - y) == x + y && R.exact_quotient(x * x + y, x) === nothing
    @test homogenize(x^2 + x + constant(1), R._bit(1), 3) == x^2 + x * z + z^2
    @test homogenize(constant(2) * x - y, R._bit(1) | R._bit(2), 3) == constant(2) * x - y
    @test R.evaluate(x^2 - constant(2), rat(3, 2)) == rat(1, 4)
end

@testset "Polynomial work and sign expansion" begin
    p = x^1000
    @test degree(p * p, 1) == 2000
    @test_throws Exhausted p^1000
    dense = R.from_coefficients(fill(constant(1), 1001), 1)
    @test_throws Exhausted dense * dense
    @test_throws Exhausted R.scale(dense, ExactInt(2), Ref(1000))
    task_local_storage(R.DEADLINE_KEY, 0.0) do
        @test_throws Interrupted p * p
    end
    logic = Logic()
    parts = [(variable(i), 1) for i in 1:17]
    f = R._product_atom(logic, parts, 1, POSITIVE)
    @test logic.ticks < 1000
    @test value(logic, f, (i => rat(1) for i in 1:17)...)
    @test !value(logic, f, (i => rat(i == 5 ? -1 : 1) for i in 1:17)...)
end

@testset "Formulas" begin
    logic = Logic()
    a = compare(logic, x - constant(1), :<=)
    @test negation(logic, negation(logic, a)) === a
    @test istrue(disjunction(logic, a, negation(logic, a))) && isfalse(conjunction(logic, a, negation(logic, a)))
    # Atoms are stated by factors: x^2 - 1 < 0 holds strictly between the roots
    f = compare(logic, x * x - constant(1), :<)
    @test value(logic, f, 1 => rat(1, 2)) && !value(logic, f, 1 => rat(1)) && !value(logic, f, 1 => rat(-2))
    @test formula_size(conjunction(logic, f, a)) >= 3
    g = homogenize(logic, compare(logic, x - constant(2), :>=), [1], 3)
    @test value(logic, g, 1 => rat(4), 3 => rat(1)) && !value(logic, g, 1 => rat(1), 3 => rat(1))
    @test istrue(simplify(logic, compare(logic, x * x + constant(1), :>)))
end

@testset "Quantifier elimination" begin
    logic = Logic()
    # ∃x x² = y  iff  y ≥ 0
    square = exists(logic, 1, compare(logic, x * x - y, :(==)))
    @test !mentions(square, 1)
    @test all(value(logic, square, 2 => rat(n)) == (n >= 0) for n in -3:3)
    # ∃x y < x < z  iff  y < z
    between = exists(logic, 1, conjunction(logic, compare(logic, y - x, :<), compare(logic, x - z, :<)))
    @test value(logic, between, 2 => rat(0), 3 => rat(1)) && !value(logic, between, 2 => rat(1), 3 => rat(1))
    # ∀x x² + y x + 1 > 0  iff  y² < 4
    positive = forall(logic, 1, compare(logic, x * x + y * x + constant(1), :>))
    @test all(value(logic, positive, 2 => rat(n, 2)) == (n^2 < 16) for n in -6:6)
    # Cubics need sign tables: ∃x x³ + x = y always holds
    @test istrue(exists(logic, 1, compare(logic, x^3 + x - y, :(==))))
    @test istrue(forall(logic, [1, 2], compare(logic, x * x + y * y, :>=)))
    @test isfalse(exists(logic, [1, 2], compare(logic, x * x + y * y + constant(1), :<=)))
    # A context only has to be respected where it holds, and its equations are used
    context = compare(logic, y - constant(2), :(==))
    fixed = exists(logic, 1, conjunction(logic, compare(logic, x * y - constant(1), :(==)), compare(logic, x - z, :<=)), context)
    @test value(logic, fixed, 2 => rat(2), 3 => rat(1, 2)) && !value(logic, fixed, 2 => rat(2), 3 => rat(1, 4))
    @test_throws ArgumentError exists(logic, 1, compare(logic, x, :>), compare(logic, x, :<))
end

@testset "One variable" begin
    logic = Logic()
    @test satisfiable_line(logic, compare(logic, x * x - constant(2), :(==)), 1)
    @test !satisfiable_line(logic, conjunction(logic, compare(logic, x, :>), compare(logic, x - constant(1), :<), compare(logic, x * x - constant(4), :>)), 1)
    # Thresholds of sets that are closed upwards
    @test positive_threshold(logic, compare(logic, x - constant(3), :>), 1) == rat(3)
    below = positive_threshold(logic, compare(logic, x * x - constant(2), :>), 1)
    @test rat(0) < below && below * below < rat(2)
    @test positive_threshold(logic, compare(logic, x, :>), 1) === nothing
    @test positive_threshold(logic, compare(logic, x, :<), 1) == rat(0)
    refine = bound_interval(logic, compare(logic, x * x - constant(2), :>), 1)
    low, high = refine(20)
    @test low < high && high - low < rat(1, 100000) && low * low < rat(2) <= high * high
end

@testset "Minimization" begin
    logic = Logic()
    f = disjunction(logic, conjunction(logic, compare(logic, x, :>=), compare(logic, x - constant(2), :<=)),
                    conjunction(logic, compare(logic, x - constant(1), :>=), compare(logic, x - constant(3), :<=)), compare(logic, y, :>))
    g = minimize(logic, f)
    @test formula_size(g) <= formula_size(f)
    @test all(value(logic, f, 1 => rat(a, 2), 2 => rat(b)) == value(logic, g, 1 => rat(a, 2), 2 => rat(b)) for a in -2:8, b in -1:1)
    domain = compare(logic, x, :>=)
    @test istrue(minimize(logic, compare(logic, x + constant(1), :>), domain))
end

@testset "Time limit" begin
    logic = Logic(; seconds=-1)
    @test_throws Interrupted (for _ in 1:100; R.checkpoint(logic); end)
    @test_throws Interrupted R.poll_deadline()
    Logic()
    @test R.poll_deadline() === nothing
end

# Differential tests: elimination against root isolation at rational points
function random_poly(rng, vars, maxdeg)
    p = constant(rand(rng, -3:3))
    for _ in 1:rand(rng, 1:3)
        term = constant(rand(rng, [-2, -1, 1, 2, 3]))
        for _ in 1:rand(rng, 0:maxdeg)
            term *= variable(rand(rng, vars))
        end
        p += term
    end
    return p
end

function random_formula(rng, logic, vars, maxdeg, depth)
    if depth == 0 || rand(rng) < 0.3
        return atom(logic, random_poly(rng, vars, maxdeg), rand(rng, [NEGATIVE, ZERO, POSITIVE, NONPOSITIVE, NONNEGATIVE, NONZERO]))
    end
    parts = Formula[random_formula(rng, logic, vars, maxdeg, depth - 1) for _ in 1:rand(rng, 2:3)]
    return rand(rng, Bool) ? conjunction(logic, parts) : disjunction(logic, parts)
end

function agrees(seed, maxdeg, nvars, with_context)
    rng = MersenneTwister(seed)
    logic = Logic(; seconds=30)
    vars = collect(1:nvars)
    f = random_formula(rng, logic, vars, maxdeg, 2)
    context = with_context ? random_formula(rng, logic, vars[2:end], 1, 1) : truth(logic, true)
    g = exists(logic, 1, f, context)
    h = minimize(logic, g)
    mentions(g, 1) && return false
    for _ in 1:10
        values = Dict{Int, Rat}(v => rat(rand(rng, -4:4), rand(rng, 1:3)) for v in vars[2:end])
        istrue(specialize(logic, context, values)) || continue
        expected = satisfiable_line(logic, specialize(logic, f, values), 1)
        istrue(specialize(logic, g, values)) == expected || return false
        istrue(specialize(logic, h, values)) == expected || return false
    end
    return true
end

@testset "Random formulas" begin
    for (maxdeg, nvars, seeds) in ((1, 3, 1:150), (2, 2, 1:150), (2, 3, 1:100), (3, 3, 1:40))
        for with_context in (false, true)
            failed = filter(seed -> !agrees(seed, maxdeg, nvars, with_context), seeds)
            isempty(failed) || @info "Disagreement" maxdeg nvars with_context failed
            @test isempty(failed)
        end
    end
end
end
