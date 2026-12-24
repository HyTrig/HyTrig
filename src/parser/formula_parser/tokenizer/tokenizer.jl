"""
    Tokenizer

This file contains all methods to convert a string into an array of tokens.
The tokens are created according to the set of grammar rules for strategy formulas.

Uses tokens defined by [`tokens.jl`].

# Functions:
- `tokenize(str::String, bindings::Bindings)::Vector{Token}`: Returns the tokenized string as an array of tokens.
- `is_name(str::AbstractString)::Bool`: Whether a string can name an agent, a location or a variable.

# Types:
- `Bindings`: Contains all binded names.
- `TokenizeError`: Describes an error that occured while tokenizing.

# Authors:
- 
"""

module Tokenizer

export Bindings, tokenize, TokenizeError, is_name

include("tokens.jl")

"""
    Bindings

Bindings contain binded variable, location or agent names.

    Bindings(agents::Set{String}, locations::Set{String}, variables::Set{String})::Bindings

Create Bindings of `agents`, `locations` and `variables`.
"""
struct Bindings
    agents::Set{String}
    locations::Set{String}
    variables::Set{String}
end

"""
    Bindings(agents::Vector{String}, locations::Vector{String}, variables::Vector{String})::Bindings

Create Bindings of `agents`, `locations` and `variables`.
"""
function Bindings(agents::Vector, locations::Vector, variables::Vector)::Bindings
    return Bindings(Set(agents), Set(locations), Set(variables))
end

# set of all valid separators
const separators::Vector{String} = Vector([
    ",",
    "(",
    ")"
])

# mapping of all keywords to their type of token
const keywords::Dict{String, Type} = Dict([
    ("F",     QuantifierToken),
    ("G",     QuantifierToken),

    ("deadlock", StateConstantToken),

    ("true",  BooleanToken),
    ("false", BooleanToken),

    ("abs",   ExpressionUnaryOperatorToken),
    ("sin",   ExpressionUnaryOperatorToken),
    ("cos",   ExpressionUnaryOperatorToken),
    ("tan",   ExpressionUnaryOperatorToken),
    ("cot",   ExpressionUnaryOperatorToken),

    ("min",   ExpressionBinaryFunctionToken),
    ("max",   ExpressionBinaryFunctionToken)
])

# mapping of all operators to their type of token
const operators::Dict{String, Type} = Dict([
    ("+",  ExpressionBinaryOperatorToken),
    ("*",  ExpressionBinaryOperatorToken),
    ("/",  ExpressionBinaryOperatorToken),
    ("^",  ExpressionBinaryOperatorToken),
    ("%",  ExpressionBinaryOperatorToken),

    ("-",  ExpressionUnBinaryOperatorToken),

    ("<",  ConstraintCompareToken),
    ("<=", ConstraintCompareToken),
    (">",  ConstraintCompareToken),
    (">=", ConstraintCompareToken),
    ("==", ConstraintCompareToken),
    ("!=", ConstraintCompareToken),

    ("&&", ConstraintBinaryOperatorToken),
    ("||", ConstraintBinaryOperatorToken),
    ("->", ConstraintBinaryOperatorToken),

    ("!",  ConstraintUnaryOperatorToken),

    ("<<", SeparatorToken),
    (">>", SeparatorToken),
    ("[[", SeparatorToken),
    ("]]", SeparatorToken),
    ("<<>>", EmptyListToken),
    ("[[]]", EmptyListToken)
])

# all symbols that occur in operators
const operator_symbols::Set{Char} = Set(Iterators.flatten(keys(operators)))

# length of the longest operator
const longest_operator::Int = maximum(length, keys(operators))

_is_letter(symbol::Char)::Bool = 'a' <= symbol <= 'z' || 'A' <= symbol <= 'Z'
_is_name_symbol(symbol::Char)::Bool = _is_letter(symbol) || isdigit(symbol) || symbol == '_'
_is_numeric_symbol(symbol::Char)::Bool = isdigit(symbol) || symbol == '.'

"""
    is_name(str::AbstractString)::Bool

Whether `str` can name an agent, a location or a variable. Names consist of letters, digits and
underscores and start with a letter. Keywords such as `F` or `min` are reserved.
"""
function is_name(str::AbstractString)::Bool
    return !isempty(str) && _is_letter(first(str)) && all(_is_name_symbol, str) && !haskey(keywords, str)
end

"""
    tokenize(str::String, bindings::Bindings)::Vector{Token}

Convert an input string `str` into ordered tokens.

# Arguments
- `str::String`: The string input to tokenize.
- `bindings::Bindings`: Sets of all user-binded words.

# Examples
```julia-repl
julia> tokenize("a + b", Bindings([], [], ["a", "b"]))
3-element Vector{Token}:
 VariableToken("a")
 OperatorToken("+")
 VariableToken("b")
```
"""
function tokenize(str::String, bindings::Bindings)::Vector{Token}
    _check_bindings(bindings)
    symbols::Vector{Char} = collect(str)
    tokens::Vector{Token} = Token[]
    i::Int = 1
    while i <= length(symbols)
        symbol::Char = symbols[i]
        if isspace(symbol)
            i += 1
        elseif string(symbol) in separators
            push!(tokens, SeparatorToken(string(symbol)))
            i += 1
        elseif symbol in operator_symbols
            stop::Int = _end_of_run(symbols, i, in(operator_symbols))
            append!(tokens, _split_operators(symbols[i:stop]))
            i = stop + 1
        elseif _is_letter(symbol)
            stop = _end_of_run(symbols, i, _is_name_symbol)
            push!(tokens, _name_token(String(symbols[i:stop]), bindings))
            i = stop + 1
        elseif isdigit(symbol)
            stop = _end_of_run(symbols, i, _is_numeric_symbol)
            push!(tokens, _numeric_token(String(symbols[i:stop])))
            i = stop + 1
        else
            throw(TokenizeError("'$symbol' is an invalid starting symbol."))
        end
    end
    return tokens
end

# A name must have one meaning, as the tokens do not depend on the context
function _check_bindings(bindings::Bindings)
    kinds = ("an agent" => bindings.agents, "a location" => bindings.locations, "a variable" => bindings.variables)
    for (i, (kind, names)) in enumerate(kinds), (other_kind, other_names) in kinds[(i + 1):end]
        isdisjoint(names, other_names) && continue
        name = minimum(intersect(names, other_names))
        throw(TokenizeError("The name '$name' is used for $kind and for $other_kind."))
    end
end

# index of the last symbol of the run that starts at position i
function _end_of_run(symbols::Vector{Char}, i::Int, belongs)::Int
    while i < length(symbols) && belongs(symbols[i + 1])
        i += 1
    end
    return i
end

# Operators may follow each other without spaces, e.g. in 'x>-1'. The longest one is always taken first.
function _split_operators(symbols::Vector{Char})::Vector{Token}
    tokens::Vector{Token} = Token[]
    i::Int = 1
    while i <= length(symbols)
        ends = min(length(symbols), i + longest_operator - 1):-1:i
        stop = findfirst(stop -> haskey(operators, String(symbols[i:stop])), ends)
        if isnothing(stop)
            throw(TokenizeError("'$(String(symbols))' is an invalid sequence of symbols."))
        end
        token = String(symbols[i:ends[stop]])
        push!(tokens, operators[token](token))
        i = ends[stop] + 1
    end
    return tokens
end

function _name_token(name::String, bindings::Bindings)::Token
    if haskey(keywords, name)
        return keywords[name](name)
    elseif name in bindings.agents
        return AgentToken(name)
    elseif name in bindings.locations
        return LocationToken(name)
    elseif name in bindings.variables
        return VariableToken(name)
    end
    throw(TokenizeError("'$name' is not defined in bindings."))
end

function _numeric_token(number::String)::Token
    if count('.', number) > 1 || number[end] == '.'
        throw(TokenizeError("'$number' is an invalid number."))
    end
    return NumericToken(number)
end

"""
    TokenizeError <: Exception

A string cannot be tokenized. `msg` is a descriptive error message.

    TokenizeError(msg::AbstractString)

Create a TokenizeError with message `msg`.
"""
struct TokenizeError <: Exception
    msg::AbstractString
end

Base.showerror(io::IO, e::TokenizeError) = print(io, e.msg)

end
