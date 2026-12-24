"""
    constraint.jl

Constraints on the variables of a game: comparisons of expressions and their Boolean
combinations.

# Types:
- `Constraint`: Abstract type of all constraints.
- `Truth`: A Boolean constant.
- `Less`, `LeQ`, `Greater`, `GeQ`, `Equal`, `NotEqual`: Comparisons of two expressions.
- `And`, `Or`, `Not`, `Imply`: Boolean combinations.

# Functions:
- `constraint_to_string(constraint::Constraint)::String`: Pretty-print a constraint.
- `get_atomic_constraints(constraint::Constraint)::Vector{Constraint}`: The atoms of a constraint.
- `get_all_variables(constraint::Constraint)::Set{Variable}`: The variables of a constraint.

# Authors:
- Moritz Maas
- Qais Hamarneh
"""

export Constraint, Truth, Less, LeQ, Greater, GeQ, Equal, NotEqual, And, Or, Not, Imply
export constraint_to_string, get_atomic_constraints

"Abstract type of all constraints."
abstract type Constraint end

"The constant `true` or `false`."
struct Truth <: Constraint
    value::Bool
end

"The comparison `left < right`."
struct Less <: Constraint
    left::ExprLike
    right::ExprLike
end

"The comparison `left <= right`."
struct LeQ <: Constraint
    left::ExprLike
    right::ExprLike
end

"The comparison `left > right`."
struct Greater <: Constraint
    left::ExprLike
    right::ExprLike
end

"The comparison `left >= right`."
struct GeQ <: Constraint
    left::ExprLike
    right::ExprLike
end

"The comparison `left == right`."
struct Equal <: Constraint
    left::ExprLike
    right::ExprLike
end

"The comparison `left != right`."
struct NotEqual <: Constraint
    left::ExprLike
    right::ExprLike
end

"The conjunction `left && right`."
struct And <: Constraint
    left::Constraint
    right::Constraint
end

"The disjunction `left || right`."
struct Or <: Constraint
    left::Constraint
    right::Constraint
end

"The negation `!constraint`."
struct Not <: Constraint
    constraint::Constraint
end

"The implication `left -> right`."
struct Imply <: Constraint
    left::Constraint
    right::Constraint
end

"""
    constraint_to_string(constraint::Constraint)::String

Pretty-print a constraint in the syntax that the parser reads.
"""
function constraint_to_string(constraint::Constraint)::String
    @match constraint begin
        Truth(value) => string(value)
        Less(left, right) => "($(expression_to_string(left)) < $(expression_to_string(right)))"
        LeQ(left, right) => "($(expression_to_string(left)) <= $(expression_to_string(right)))"
        Greater(left, right) => "($(expression_to_string(left)) > $(expression_to_string(right)))"
        GeQ(left, right) => "($(expression_to_string(left)) >= $(expression_to_string(right)))"
        Equal(left, right) => "($(expression_to_string(left)) == $(expression_to_string(right)))"
        NotEqual(left, right) => "($(expression_to_string(left)) != $(expression_to_string(right)))"
        And(left, right) => "($(constraint_to_string(left)) && $(constraint_to_string(right)))"
        Or(left, right) => "($(constraint_to_string(left)) || $(constraint_to_string(right)))"
        Not(c) => "!$(constraint_to_string(c))"
        Imply(left, right) => "($(constraint_to_string(left)) -> $(constraint_to_string(right)))"
    end
end

"""
    get_atomic_constraints(constraint::Constraint)::Vector{Constraint}

The comparisons and Boolean constants in a constraint, from left to right.
"""
function get_atomic_constraints(constraint::Constraint)::Vector{Constraint}
    @match constraint begin
        Truth(_) => [constraint]
        Less(left, right) => [constraint]
        LeQ(left, right) => [constraint]
        Greater(left, right) => [constraint]
        GeQ(left, right) => [constraint]
        Equal(left, right) => [constraint]
        NotEqual(left, right) => [constraint]
        And(left, right) => [get_atomic_constraints(left); get_atomic_constraints(right)]
        Or(left, right) => [get_atomic_constraints(left); get_atomic_constraints(right)]
        Not(c) => get_atomic_constraints(c)
        Imply(left, right) => [get_atomic_constraints(left); get_atomic_constraints(right)]
    end
end

"""
    get_all_variables(constraint::Constraint)::Set{Variable}

The variables that occur in a constraint.
"""
function get_all_variables(constraint::Constraint)::Set{Variable}
    result = Set{Variable}()
    for atom in get_atomic_constraints(constraint)
        atom isa Truth || union!(result, get_all_variables(atom.left), get_all_variables(atom.right))
    end
    return result
end
