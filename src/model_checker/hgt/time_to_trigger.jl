"""
    time_to_trigger.jl

The timed evolution of a Hybrid Game with Triggers. A `Flow_Run` integrates the flow of a
location and returns the instants at which a condition can change, in order.

Comparisons round the difference to four decimal places. Enclosures locate
crossings of the half-unit thresholds, extrema and discontinuities. Both sides
of each threshold are needed because a tie rounds to zero.

# Types:
- `Compiled_Location`: The flow and the conditions of a location as compiled functions.
- `Instant`: A point in time with the values of all variables.
- `Flow_Run`: A running evolution.
- `Evolution_Error`: Thrown if a flow has no reliable solution.

# Functions:
- `compile_location(loc, conditions, full_index)::Compiled_Location`: Compile a location.
- `next_instant!(run::Flow_Run)::Union{Instant, Nothing}`: Continue to the next instant.

# Authors:
-
"""

using LinearAlgebra: mul!

export Evolution_Error

"Values that differ by at most this much cannot be distinguished by constraints, which round to four digits."
const TOLERANCE = 0.00005

# The values of `l - r` at which instants are located
const LEVELS = (-TOLERANCE, TOLERANCE)

# Changes of a condition that are far below the tolerance
const NEGLIGIBLE = 1e-6

# Fraction of a solver step below which a time interval is not divided further
const SHORTEST = 2.0^-44

# Limit on the evaluations of enclosures in one solver step
const MAX_DIVISIONS = 10^7

"""
    Evolution_Error(message)

The flow of a location has no reliable numerical solution up to the time at which the answer
would be decided, e.g. because it grows without bound. There is no answer in this case.
"""
struct Evolution_Error <: Exception
    message::String
end

Base.showerror(io::IO, e::Evolution_Error) = print(io, e.message)

"""
    Condition

The difference `l - r` of a comparison as function of all values, with the positions of the
flow variables that it contains.
"""
struct Condition
    value::FullFn
    enclosure::EnclosureFn
    dependencies::Vector{Int}
end

"""
    Compiled_Location

All functions that the timed evolution in one location needs, compiled once per query.

# Fields
- `flow_fns`: The derivative of each flow variable.
- `flow_to_full`: The position of each flow variable in the valuation.
- `conditions`: The conditions that change with the flow. Those of the invariant come first.
- `bounds`: The number of conditions that belong to the invariant.
- `invariant`: The invariant.
- `bound_atoms`: The comparison of the invariant for each of its conditions.
"""
struct Compiled_Location
    name::Symbol
    flow_fns::Vector{PartialFn}
    flow_to_full::Vector{Int}
    conditions::Vector{Condition}
    bounds::Int
    invariant::ConstraintFn
    bound_atoms::Vector{ConstraintFn}
end

"""
    compile_location(loc::HGT_Location, conditions::Vector{Constraint}, full_index)::Compiled_Location

Compile the flow and the invariant of a location and the atomic `conditions` of the query,
the termination conditions and the triggers.
"""
function compile_location(loc::HGT_Location, conditions::Vector{Constraint}, full_index)::Compiled_Location
    flow_index = partial_variable_indices(loc.flow)
    moving(atom) = !(atom isa Truth) && any(in(keys(loc.flow)), get_all_variables(atom))
    bounds = unique(filter(moving, get_atomic_constraints(loc.invariant)))
    others = setdiff(unique(filter(moving, conditions)), bounds)
    atoms = Constraint[bounds; others]
    differences = ExprLike[Sub(atom.left, atom.right) for atom in atoms]
    dependencies = [Int[flow_index[v] for v in get_all_variables(e) if haskey(flow_index, v)] for e in differences]
    return Compiled_Location(
        loc.name,
        compile_partial_expressions(values(loc.flow), full_index, flow_index),
        Int[full_index[var] for var in keys(loc.flow)],
        map(Condition, compile_expressions(differences, full_index), compile_enclosures(differences, full_index), dependencies),
        length(bounds),
        ConstraintFn(compile_constraint(loc.invariant, full_index)),
        ConstraintFn[ConstraintFn(compile_constraint(atom, full_index)) for atom in bounds]
    )
end

"""
    Instant(values, time)

The values of all variables, in valuation order, after some time in a location.
"""
struct Instant
    values::Vector{Float64}
    time::Float64
end

"""
    Flow_Run(location::Compiled_Location, values::Vector{Float64}, horizon::Float64)

The evolution from `values` in a location for the time `horizon`. `next_instant!` returns the
instants after the start. `since[k]` is the number of the first instant from which the `k`-th
condition of the invariant stayed within the tolerance of its bound, where the start is
instant 1.
"""
mutable struct Flow_Run{I}
    const location::Compiled_Location
    const horizon::Float64
    const integrator::I
    # Coefficients of the solution in the current step, one column per flow variable
    const solution::Matrix{Float64}
    const increments::Matrix{Float64}
    const sample::Vector{Float64}
    pause::Function
    # The current values and enclosures of all variables, overwritten by every evaluation
    const values::Vector{Float64}
    const whole::Vector{Enclosure}
    const part::Vector{Enclosure}
    # Fractions of the current step at which there is an instant, and the number of those returned
    const pending::Vector{Float64}
    returned::Int
    position::Float64
    divisions::Int
    count::Int
    const since::Vector{Int}
end

const SOLVER_VERBOSITY = DEVerbosity(SciMLLogging.None())

function Flow_Run(location::Compiled_Location, values::Vector{Float64}, horizon::Float64)
    n = length(location.flow_to_full)
    integrator = nothing
    if n > 0 && horizon > 0
        problem = ODEProblem(_flow_rhs!, values[location.flow_to_full], (0.0, horizon),
                             (full=copy(values), flow_fns=location.flow_fns))
        # Failures are reported by `next_instant!`, and only if they matter
        integrator = init(problem, Tsit5(); abstol=1e-6, reltol=1e-6, maxiters=10^6, save_everystep=false,
                          save_start=false, save_end=false, dense=false, calck=true, verbose=SOLVER_VERBOSITY)
    end
    enclosures = Enclosure[Enclosure(x) for x in values]
    return Flow_Run(location, horizon, integrator, zeros(5, n), zeros(4, n), zeros(n), () -> nothing,
                    copy(values), enclosures, copy(enclosures),
                    Float64[], 0, 0.0, 0, 1, ones(Int, location.bounds))
end

# --------------------------------------------------------------------------- #
# The solution within a step
# --------------------------------------------------------------------------- #

# The interpolant of Tsit5 is a polynomial of degree four in the fraction of the step. This
# matrix maps its increments at 1/4, 1/2, 3/4 and 1 to the coefficients of degree one to four.
const INTERPOLATION = inv([x^k for x in (0.25, 0.5, 0.75, 1.0), k in 1:4])

"Advance the solver by one step and compute the solution in it."
function _step!(run::Flow_Run)
    integrator = run.integrator
    step!(integrator)
    status = check_error(integrator)
    if !(status in (ReturnCode.Success, ReturnCode.Default)) || !all(isfinite, integrator.u)
        # Without a solution the steps become smaller and smaller, so many steps alone are no proof
        problem = status == ReturnCode.MaxIters ? "needs too many solver steps" : "has no solution"
        throw(Evolution_Error("the flow of location $(run.location.name) $problem beyond time " *
                              "$(round4(integrator.tprev)) after entering it (solver status: $status)"))
    end
    width = integrator.t - integrator.tprev
    increments = run.increments
    for (row, x) in enumerate((0.25, 0.5, 0.75))
        integrator(run.sample, integrator.tprev + x * width)
        increments[row, :] .= run.sample .- integrator.uprev
    end
    increments[4, :] .= integrator.u .- integrator.uprev
    run.solution[1, :] .= integrator.uprev
    mul!(@view(run.solution[2:5, :]), INTERPOLATION, increments)
    return
end

"Set the variables in `positions` to their values at fraction `x` of the current step."
function _move!(run::Flow_Run, x::Float64, positions=eachindex(run.location.flow_to_full))
    c = run.solution
    for j in positions
        run.values[run.location.flow_to_full[j]] = x == 1.0 ? run.integrator.u[j] :
            c[1, j] + x * (c[2, j] + x * (c[3, j] + x * (c[4, j] + x * c[5, j])))
    end
    return run.values
end

"The value of a condition at fraction `x` of the current step."
_value(run::Flow_Run, k::Condition, x::Float64)::Float64 = k.value(_move!(run, x, k.dependencies))

"Bounds of the `j`-th flow variable and its derivative on the fractions `[a, b]` of the current step."
function _enclose(run::Flow_Run, j::Int, a::Float64, b::Float64)::Enclosure
    c1, c2, c3, c4, c5 = @view run.solution[:, j]
    m, r = (a + b) / 2, (b - a) / 2
    # The Taylor expansion at the center m, where the offset is in [-r, r]
    p0 = c1 + m * (c2 + m * (c3 + m * (c4 + m * c5)))
    p1 = c2 + m * (2c3 + m * (3c4 + m * 4c5))
    p2 = c3 + m * (3c4 + m * 6c5)
    p3 = c4 + m * 4c5
    even = p2 * r^2, c5 * r^4
    odd = abs(p1) * r + abs(p3) * r^3
    slope_even, slope_odd = 3p3 * r^2, abs(2p2) * r + abs(4c5) * r^3
    return Enclosure(p0 - odd + sum(min.(even, 0.0)), p0 + odd + sum(max.(even, 0.0)),
                     p1 - slope_odd + min(slope_even, 0.0), p1 + slope_odd + max(slope_even, 0.0))
end

"Bounds of a condition and its derivative on the fractions `[a, b]` of the current step."
function _enclose(run::Flow_Run, k::Condition, a::Float64, b::Float64)::Enclosure
    run.divisions += 1
    run.divisions % 1024 == 0 && run.pause()
    run.divisions > MAX_DIVISIONS &&
        throw(Evolution_Error("a condition changes too often in location $(run.location.name)"))
    for j in k.dependencies
        run.part[run.location.flow_to_full[j]] = _enclose(run, j, a, b)
    end
    return k.enclosure(run.part)
end

# --------------------------------------------------------------------------- #
# Locating instants
# --------------------------------------------------------------------------- #

"A zero in `[a, b]` of `f`, which has the values `fa` and `fb` of different signs at the ends (Illinois method)."
function _zero(f, a::Float64, b::Float64, fa::Float64, fb::Float64)::Float64
    side = 0
    for i in 1:200
        x = i % 8 == 0 ? (a + b) / 2 : (a * fb - b * fa) / (fb - fa)
        a < x < b || (x = (a + b) / 2)
        (x == a || x == b) && break
        fx = f(x)
        iszero(fx) && return x
        if signbit(fx) == signbit(fa)
            a, fa = x, fx
            side == 1 && (fb /= 2)
            side = 1
        else
            b, fb = x, fx
            side == -1 && (fa /= 2)
            side = -1
        end
    end
    return b
end

"Add the fractions in `[a, b]` at which the condition crosses a level. It is monotone there."
function _locate_crossings!(run::Flow_Run, k::Condition, a::Float64, b::Float64)
    fa, fb = _value(run, k, a), _value(run, k, b)
    for level in LEVELS
        outside(v) = level < 0 ? round4(v) < 0 : round4(v) > 0
        initial = outside(fa)
        initial == outside(fb) && continue
        # Bracket the change of the actual predicate, including ties. One
        # sample at the root alone can miss a strict comparison.
        lo, hi = a, b
        for _ in 1:64
            mid = (lo + hi) / 2
            lo < mid < hi || break
            if outside(_value(run, k, mid)) == initial
                lo = mid
            else
                hi = mid
            end
        end
        push!(run.pending, lo, hi)
    end
end

"""
Add all fractions in `[a, b]` at which the condition can change. An interval is divided until
the condition stays out of the tolerance, is monotone, or hardly changes.
"""
function _locate!(run::Flow_Run, k::Condition, a::Float64, b::Float64, bounds::Enclosure)
    (bounds.low > TOLERANCE || bounds.high < -TOLERANCE) && return
    (bounds.slope_low > 0 || bounds.slope_high < 0) && return _locate_crossings!(run, k, a, b)
    low, high = bounds.low, bounds.high
    if high - low > NEGLIGIBLE && isfinite(bounds.slope_low) && isfinite(bounds.slope_high)
        # The mean value theorem gives better bounds for the difference of values that change alike
        center = _value(run, k, (a + b) / 2)
        reach = max(-bounds.slope_low, bounds.slope_high) * (b - a) / 2
        low, high = max(low, center - reach), min(high, center + reach)
        (low > TOLERANCE || high < -TOLERANCE) && return
    end
    if high - low <= NEGLIGIBLE
        # The extremum, if there is one, is where the derivative changes its sign
        slope(x) = _enclose(run, k, x, x)
        left, right = slope(a), slope(b)
        l, r = left.slope_low + left.slope_high, right.slope_low + right.slope_high
        if l * r < 0
            extremum = _zero(x -> (s = slope(x); s.slope_low + s.slope_high), a, b, l, r)
            push!(run.pending, extremum)
            _locate_crossings!(run, k, a, extremum)
            return _locate_crossings!(run, k, extremum, b)
        elseif l == 0 || r == 0
            push!(run.pending, l == 0 ? a : b)
        end
        return _locate_crossings!(run, k, a, b)
    end
    # The condition jumps, e.g. at a pole
    b - a <= SHORTEST && return append!(run.pending, (a, b))
    m = (a + b) / 2
    _locate!(run, k, a, m, _enclose(run, k, a, m))
    _locate!(run, k, m, b, _enclose(run, k, m, b))
    return
end

"Find all instants of the current step."
function _find_instants!(run::Flow_Run)
    empty!(run.pending)
    run.returned, run.position, run.divisions = 0, 0.0, 0
    flow_to_full = run.location.flow_to_full
    for j in eachindex(flow_to_full)
        run.whole[flow_to_full[j]] = _enclose(run, j, 0.0, 1.0)
    end
    for k in run.location.conditions
        bounds = k.enclosure(run.whole)
        bounds.high == bounds.low && continue
        _locate!(run, k, 0.0, 1.0, bounds)
    end
    # The start of the step belongs to the previous one
    filter!(>(0.0), run.pending)
    run.integrator.t >= run.horizon && push!(run.pending, 1.0)
    unique!(sort!(run.pending))
    return
end

"""
    next_instant!(run::Flow_Run, pause=() -> nothing)::Union{Instant, Nothing}

The next instant at which a condition can change, or `nothing` after the last one, which is at
the horizon. Throws an `Evolution_Error` if the solution ends before that.
"""
function next_instant!(run::Flow_Run, pause=() -> nothing)::Union{Instant, Nothing}
    run.pause = pause
    if isnothing(run.integrator)
        # Without a flow only time passes
        (run.horizon > 0 && run.count == 1) || return nothing
        run.count += 1
        return Instant(copy(run.values), run.horizon)
    end
    steps = 0
    while run.returned == length(run.pending)
        run.integrator.t >= run.horizon && return nothing
        # A long integration may produce no events at which the search could yield.
        steps += 1
        steps % 256 == 0 && pause()
        _step!(run)
        _find_instants!(run)
    end
    run.returned += 1
    run.count += 1
    x = run.pending[run.returned]
    # No condition of the invariant enters or leaves the tolerance between two instants, so the middle decides
    _move!(run, (run.position + x) / 2)
    _update_since!(run)
    _move!(run, x)
    _update_since!(run)
    run.position = x
    integrator = run.integrator
    time = x == 1.0 ? integrator.t : integrator.tprev + x * (integrator.t - integrator.tprev)
    return Instant(copy(run.values), time)
end

function _update_since!(run::Flow_Run)
    for k in 1:run.location.bounds
        abs(run.location.conditions[k].value(run.values)) <= TOLERANCE * (1 + NEGLIGIBLE) || (run.since[k] = run.count)
    end
end
