"""
    FormulaParser

This file contains all methods to parse an array of tokens to an abstract syntax tree.
The tokens are parsed according to the set of grammar rules for strategy formulas.

Uses tokens defined by [`tokenizer.jl`], [`grammar.jl`].

# Functions:
- `parse_formula(str::String, bindings::Bindings, level::ParseLevel)`: Returns the parsed logic formula.

# Authors:
- 
"""

module FormulaParser

include("tokenizer/tokenizer.jl")
using .Tokenizer
import .Tokenizer: to_string
export Bindings, TokenizeError, is_name

export parse_formula

include("ast_nodes.jl")
include("grammar.jl")

"""
    parse_formula(str::String, bindings::Bindings, level::ParseLevel)::Union{Strategy_Formula, State_Formula, Constraint, ExprLike, Nothing}

Convert an input string `str` into a parsed logic formula.
Calls `tokenize`, `_parse_tokens` and `_to_logic`.

# Arguments
- `str::String`: The string input to parse.
- `bindings::Bindings`: Sets of all user-binded words.
- `level::ParseLevel`: Defines level on which to parse.

# Examples
```julia-repl
julia> parse_formula("a + b", Bindings([], [], ["a", "b"]), expression)
Add(Var(:a), Var(:b))
```
"""
function parse_formula(str::String, bindings::Bindings, level::ParseLevel)::Union{ASTNode, Nothing}
    return _parse_tokens(tokenize(str, bindings), level)
end

function _parse_tokens(tokens::Vector{Token}, level::ParseLevel = strategy)::Union{ASTNode, Nothing}
    if isnothing(tokens) || length(tokens) == 0
        return nothing
    end
    
    parsed_tokens::ParseVector = ParseVector(tokens)
    for grammar in get(level_to_grammar, level, [])
        parsed_tokens = _parse_grammar(parsed_tokens, grammar)
    end

    if length(parsed_tokens) > 1
        throw(ParseError("Cannot parse tokens $(_get_token_string(parsed_tokens))."))
    elseif length(parsed_tokens) == 1 && !(parsed_tokens[1] isa ASTNode)
        throw(ParseError("Unparsed token '$(to_string(parsed_tokens[1]))'."))
    end
    return parsed_tokens[1]
end

# Largest number of tokens on the right of a token that a grammar rule or `_binds_operands` looks at
const GRAMMAR_REACH = 5

# The partially parsed tokens. `parsed` is a stack that contains everything before `next`.
mutable struct ParseState
    parsed::ParseVector
    tokens::ParseVector
    next::Int
end

# token at position i, counted from the bottom of the stack, or nothing if there is none
function _token_at(parse_state::ParseState, i::Int)::Union{Token, ASTNode, Nothing}
    i < 1 && return nothing
    i <= length(parse_state.parsed) && return parse_state.parsed[i]
    return get(parse_state.tokens, parse_state.next + i - length(parse_state.parsed) - 1, nothing)
end

# Apply all rules of the grammar until none matches. A rule can only match after one of the tokens it
# looks at has changed, so it is sufficient to try the tokens close to the top of the stack.
function _parse_grammar(tokens::ParseVector, grammar::Grammar)::ParseVector
    parse_state = ParseState(ParseVector(undef, 0), tokens, 1)
    while parse_state.next <= length(tokens)
        push!(parse_state.parsed, tokens[parse_state.next])
        parse_state.next += 1
        while _reduce_top!(parse_state, grammar)
        end
    end
    return parse_state.parsed
end

# apply one rule of the grammar close to the top of the stack, if one matches
function _reduce_top!(parse_state::ParseState, grammar::Grammar)::Bool
    top::Int = length(parse_state.parsed)
    for i in max(1, top - GRAMMAR_REACH):top
        rule::Union{GrammarRule, Nothing} = _find_grammar_rule(i, parse_state, grammar)
        isnothing(rule) && continue
        first_token::Int, last_token::Int = i - length(rule.left_tokens), i + length(rule.right_tokens)
        left_tokens::ParseVector = [_token_at(parse_state, k) for k in first_token:(i - 1)]
        right_tokens::ParseVector = [_token_at(parse_state, k) for k in (i + 1):last_token]
        node::ASTNode = rule.parse(left_tokens, _token_at(parse_state, i), right_tokens)
        remaining::ParseVector = parse_state.parsed[(last_token + 1):end]
        parse_state.next += max(0, last_token - top)
        resize!(parse_state.parsed, first_token - 1)
        push!(parse_state.parsed, node)
        append!(parse_state.parsed, remaining)
        return true
    end
    return false
end

# first grammar rule that matches the tokens around position i and may be applied
function _find_grammar_rule(i::Int, parse_state::ParseState, grammar::Grammar)::Union{GrammarRule, Nothing}
    for rule in get(grammar, typeof(_token_at(parse_state, i)), GrammarRule[])
        if _match_grammar_rule(rule, i, parse_state)
            return _binds_operands(rule, i, parse_state) ? rule : nothing
        end
    end
    return nothing
end

function _match_grammar_rule(rule::GrammarRule, i::Int, parse_state::ParseState)::Bool
    start::Int = i - length(rule.left_tokens) - 1
    return all(k -> _matches(rule.left_tokens[k], _token_at(parse_state, start + k)), eachindex(rule.left_tokens)) &&
        all(k -> _matches(rule.right_tokens[k], _token_at(parse_state, i + k)), eachindex(rule.right_tokens))
end

_matches(expected::Token, token)::Bool = token == expected
_matches(expected::Type, token)::Bool = token isa expected

# An operator has to wait while a neighboring operator binds one of its operands more tightly,
# even if that neighbor cannot be parsed yet, e.g. '+' in a + b * (c + d). Operators of equal
# strength associate to the left, except for implications.
function _binds_operands(rule::GrammarRule, i::Int, parse_state::ParseState)::Bool
    token::Union{Token, ASTNode} = _token_at(parse_state, i)
    if !haskey(operator_type_to_strength, typeof(token))
        return true
    end
    strengths::Dict{String, Int} = operator_type_to_strength[typeof(token)]
    right::Int = _neighbor_strength(i + 2, parse_state, strengths)
    if isempty(rule.left_tokens)
        # A sign is weaker than a power. After an operand it is a subtraction.
        left_token = _token_at(parse_state, i - 1)
        return !(left_token isa ASTNode) && left_token != SeparatorToken(")") && right <= sign_strength
    end
    strength::Int = strengths[token.type]
    left::Int = _neighbor_strength(i - 2, parse_state, strengths)
    return token.type in right_associative ? left <= strength && right < strength : left < strength && right <= strength
end

# binding strength of the token at position i, or -1 if it is not an operator of the same kind
function _neighbor_strength(i::Int, parse_state::ParseState, strengths::Dict{String, Int})::Int
    token = _token_at(parse_state, i)
    if get(operator_type_to_strength, typeof(token), nothing) !== strengths
        return -1
    end
    return strengths[token.type]
end

function _get_token_string(tokens::ParseVector)::String
    token_strings::Vector{String} = ["'$(to_string(token))'" for token in tokens]
    return String(join(token_strings, ", "))
end

end
