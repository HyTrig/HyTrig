"""
    RealArithmetic

Exact decision procedure for first-order real arithmetic, written in plain Julia. It
only uses the integers of the Julia standard library. No number is ever rounded.

Formulas are quantifier-free. `exists` and `forall` eliminate a quantifier as soon as
it is introduced and return an equivalent quantifier-free formula.

# Files:
- `integers.jl`: Integers that are fast while they are small.
- `polynomials.jl`: Polynomials with integer coefficients, gcd and factors.
- `formulas.jl`: Shared quantifier-free formulas in negation normal form.
- `roots.jl`: Formulas with a single variable, solved by isolating real roots.
- `simplification.jl`: Simplification of formulas under assumptions.
- `simplex.jl`: Exact linear programming, used to remove redundant parts of formulas.
- `elimination.jl`: Quantifier elimination.

# Authors:
-
"""
module RealArithmetic

export Poly, Formula, Logic, Knowledge, Interrupted, Exhausted, MAX_VARIABLES
export constant, variable, substitute, isconstant, constant_value, degree
export atom, compare, conjunction, disjunction, negation, truth, istrue, isfalse, mentions
export NEGATIVE, ZERO, POSITIVE, NONPOSITIVE, NONNEGATIVE, NONZERO
export exists, forall, simplify, minimize, assuming, positive_threshold, bound_interval, formula_size
export specialize, evaluate, satisfiable_line, Rat, ExactInt, atoms, homogenize

include("integers.jl")
include("polynomials.jl")
include("formulas.jl")
include("roots.jl")
include("simplification.jl")
include("simplex.jl")
include("elimination.jl")

end
