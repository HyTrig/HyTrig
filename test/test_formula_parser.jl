module TestFormulaParser

using Test

include("../src/parser/formula_parser/formula_parser.jl")
using .FormulaParser

@testset "Formula Parser Tests" begin
    # test expressions

    ast::Union{ASTNode, Nothing} = parse_formula("", Bindings([], [], []), expression)
    @test isnothing(ast)

    bindings = Bindings([], [], ["a", "b"])
    ast = parse_formula("a+b", bindings, expression)
    @test ast == ExpressionBinaryOperation("+", VariableNode("a"), VariableNode("b"))
    @test to_string(ast) == "(a)+(b)"
    @test ast == parse_formula("(a+b)", bindings, expression)
    @test ast == parse_formula("((a)+b)", bindings, constraint)
    @test ast == parse_formula("(a+(b))", bindings, state)
    @test ast == parse_formula("((a)+(b))", bindings, strategy)
    @test ast == parse_formula("(a)+(b)", bindings, strategy)
    @test_throws ParseError("Cannot parse tokens 'a', '(', '+', ')', 'b'.") parse_formula("a(+)b", bindings, expression)
    @test_throws ParseError("Cannot parse tokens 'a', '(', ')', '+', 'b'.") parse_formula("a()+b", bindings, expression)
    @test_throws ParseError("Cannot parse tokens '(a)+(b)', ')'.") parse_formula("a+b)", bindings, expression)

    bindings = Bindings([], [], ["a"])
    ast = parse_formula("-a", bindings, expression)
    @test ast == ExpressionUnaryOperation("-", VariableNode("a"))
    @test to_string(ast) == "-(a)"
    @test ast == parse_formula("-(a)", bindings, expression)
    @test ast == parse_formula("(-(a))", bindings, constraint)
    @test_throws ParseError("Cannot parse tokens '(', '-', ')', 'a'.") parse_formula("(-)(a)", bindings, expression)

    bindings = Bindings([], [], ["a", "b"])
    ast = parse_formula("b+(-a)", bindings, expression)
    @test ast == ExpressionBinaryOperation("+", VariableNode("b"), ExpressionUnaryOperation("-", VariableNode("a")))
    @test to_string(ast) == "(b)+(-(a))"
    @test ast == parse_formula("b+ -a", bindings, expression)
    @test ast == parse_formula("(b+(-a))", bindings, constraint)
    @test parse_formula("a+-b", bindings, expression) == parse_formula("a + (-b)", bindings, expression)

    bindings = Bindings([], [], ["a", "b", "c"])
    ast = parse_formula("a+b-c", bindings, expression)
    @test to_string(ast) == "((a)+(b))-(c)"
    @test ast == ExpressionBinaryOperation("-", ExpressionBinaryOperation("+", VariableNode("a"), VariableNode("b")), VariableNode("c"))
    
    bindings = Bindings([], [], ["a", "b"])
    ast = parse_formula("a*sin(b)", bindings, expression)
    @test ast == ExpressionBinaryOperation("*", VariableNode("a"), ExpressionUnaryOperation("sin", VariableNode("b")))
    @test to_string(ast) == "(a)*(sin(b))"

    bindings = Bindings([], [], [])
    ast = parse_formula("cot(0)/10", bindings, expression)
    @test ast == ExpressionBinaryOperation("/", ExpressionUnaryOperation("cot", ExpressionConstant(0.0)), ExpressionConstant(10.0))
    @test to_string(ast) == "(cot(0.0))/(10.0)"
    @test ast == parse_formula("(cot(((0)))/(10))", bindings, expression)

    bindings = Bindings([], [], ["x", "y", "z"])
    ast = parse_formula("x + y * z", bindings, expression)
    @test ast == ExpressionBinaryOperation("+", VariableNode("x"), ExpressionBinaryOperation("*", VariableNode("y"), VariableNode("z")))
    @test to_string(ast) == "(x)+((y)*(z))"
    @test ast == parse_formula("x + (y * z)", bindings, expression)
    @test ast == parse_formula("x + (y) * z", bindings, constraint)

    ast = parse_formula("x - y * z", bindings, expression)
    @test ast == ExpressionBinaryOperation("-", VariableNode("x"), ExpressionBinaryOperation("*", VariableNode("y"), VariableNode("z")))
    @test to_string(ast) == "(x)-((y)*(z))"
    @test ast == parse_formula("x - (y * z)", bindings, expression)
    @test ast == parse_formula("x - (y) * z", bindings, constraint)

    ast = parse_formula("x * y - z", bindings, expression)
    @test ast == ExpressionBinaryOperation("-", ExpressionBinaryOperation("*", VariableNode("x"), VariableNode("y")), VariableNode("z"))
    @test to_string(ast) == "((x)*(y))-(z)"
    @test ast == parse_formula("(x * y) - z", bindings, expression)
    @test ast == parse_formula("x * y - (z)", bindings, constraint)

    bindings = Bindings([], [], ["y", "z"])
    ast = parse_formula("-y * z", bindings, expression)
    @test ast == ExpressionBinaryOperation("*", ExpressionUnaryOperation("-", VariableNode("y")), VariableNode("z"))
    @test to_string(ast) == "(-(y))*(z)"
    @test ast == parse_formula("-(y) * z", bindings, expression)
    @test ast != parse_formula("-(y * z)", bindings, constraint)

    bindings = Bindings([], [], ["x", "y", "z"])
    ast = parse_formula("x ^ y - z * 10", bindings, expression)
    @test ast == ExpressionBinaryOperation(
        "-",
        ExpressionBinaryOperation("^", VariableNode("x"), VariableNode("y")),
        ExpressionBinaryOperation("*", VariableNode("z"), ExpressionConstant(10.0))
    )
    @test to_string(ast) == "((x)^(y))-((z)*(10.0))"

    ast = parse_formula("min(max(x, y), z)", bindings, expression)
    @test ast == ExpressionBinaryOperation("min", ExpressionBinaryOperation("max", VariableNode("x"), VariableNode("y")), VariableNode("z"))
    @test to_string(ast) == "min(max(x,y),z)"

    # test constraints

    bindings = Bindings([], [], ["x", "y"])
    ast = parse_formula("x < y + 10", bindings, constraint)
    @test ast == ConstraintBinaryOperation("<", VariableNode("x"), ExpressionBinaryOperation("+", VariableNode("y"), ExpressionConstant(10.0)))
    @test to_string(ast) == "(x)<((y)+(10.0))"
    @test ast == parse_formula("x < (y + 10)", bindings, constraint)
    @test ast == parse_formula("(x < (y + 10))", bindings, state)
    @test ast == parse_formula("(x) < (y + 10)", bindings, strategy)
    @test ast == parse_formula("((x) < (y + 10))", bindings, strategy)
    @test_throws ParseError("Cannot parse tokens '(x)<(y)', '+', '10.0'.") parse_formula("(x < y) + 10", bindings, constraint)

    ast = parse_formula("true && x < y", bindings, constraint)
    @test ast == ConstraintBinaryOperation("&&", ConstraintConstant(true), ConstraintBinaryOperation("<", VariableNode("x"), VariableNode("y")))
    @test to_string(ast) == "(true)&&((x)<(y))"
    @test ast == parse_formula("(true) && (x < y)", bindings, constraint)
    @test_throws ParseError("Cannot parse tokens '(', 'true', '&&', 'x', ')', '<', 'y'.") parse_formula("(true && x) < y", bindings, constraint)

    bindings = Bindings([], [], ["x"])
    ast = parse_formula("x < 10 && false", bindings, constraint)
    @test ast == ConstraintBinaryOperation("&&", ConstraintBinaryOperation("<", VariableNode("x"), ExpressionConstant(10.0)), ConstraintConstant(false))
    @test to_string(ast) == "((x)<(10.0))&&(false)"

    bindings = Bindings([], [], [])
    ast = parse_formula("true || false && false", bindings, constraint)
    @test ast == ConstraintBinaryOperation("||", ConstraintConstant(true), ConstraintBinaryOperation("&&", ConstraintConstant(false), ConstraintConstant(false)))
    @test to_string(ast) == "(true)||((false)&&(false))"

    # test states

    bindings = Bindings([], ["loc"], [])
    ast = parse_formula("true && loc", bindings, state)
    @test ast == StateBinaryOperation("&&", ConstraintConstant(true), LocationNode("loc"))
    @test to_string(ast) == "(true)&&(loc)"

    bindings = Bindings([], ["loc1", "loc2"], [])
    ast = parse_formula("true || false || !loc1 && loc2", bindings, state)
    @test ast == StateBinaryOperation(
        "||",
        ConstraintBinaryOperation("||", ConstraintConstant(true), ConstraintConstant(false)),
        StateBinaryOperation("&&", StateUnaryOperation("!", LocationNode("loc1")), LocationNode("loc2"))
    )
    @test to_string(ast) == "((true)||(false))||((!(loc1))&&(loc2))"

    # test strategies

    bindings = Bindings(["a", "b"], [], [])
    ast = parse_formula("<<a,b>> F true", bindings, strategy)
    @test ast == Quantifier(false, false, Agents(false, AgentList(["a", "b"])), ConstraintConstant(true))
    @test to_string(ast) == "<<a,b>>F(true)"
    @test ast == parse_formula("(<<a,b>> F (true))", bindings, strategy)
    @test_throws ParseError("Cannot parse tokens '<<', '(', 'a,b', ')', '>>', 'F', 'true'.") parse_formula("<<(a,b)>> F true", bindings, strategy)
    @test_throws ParseError("Cannot parse tokens '(', '<<', '(', 'a', ')', ',', '(', 'b', ')', '>>', 'F', 'true', ')'.") parse_formula("(<<(a),(b)>> F (true))", bindings, strategy)

    bindings = Bindings(["a"], [], ["x", "y"])
    ast = parse_formula("<<a>> F x>5", bindings, strategy)
    @test ast == Quantifier(
        false, false, Agents(false, AgentList(["a"])),
        ConstraintBinaryOperation(">", VariableNode("x"), ExpressionConstant(5.0))
    )
    @test to_string(ast) == "<<a>>F((x)>(5.0))"
    @test ast == parse_formula("((<< a >> F x>5))", bindings, strategy)
    @test ast == parse_formula("(<<a>> F x>5)", bindings, strategy)

    bindings = Bindings([], [], ["x", "y"])
    ast = parse_formula("<< >> F x>5 && y<10", bindings, strategy)
    @test ast == Quantifier(
        false,
        false,
        Agents(false, AgentList([])),
        ConstraintBinaryOperation(
            "&&",
            ConstraintBinaryOperation(">", VariableNode("x"), ExpressionConstant(5.0)),
            ConstraintBinaryOperation("<", VariableNode("y"), ExpressionConstant(10.0)),
        )
    )
    @test to_string(ast) == "<<>>F(((x)>(5.0))&&((y)<(10.0)))"
    @test ast == parse_formula("(<< >> F (x>5 && y<10))", bindings, strategy)
    @test ast == parse_formula("(<<>> F (x>5 && y<10))", bindings, strategy)

    bindings = Bindings([], [], [])
    ast = parse_formula("<< >> F deadlock", bindings, strategy)
    @test ast ==Quantifier(
        false,
        false,
        Agents(false, AgentList([])),
        StateConstant("deadlock")
    )
    @test to_string(ast) == "<<>>F(deadlock)"
    @test ast == parse_formula("(<< >> F (deadlock))", bindings, strategy)

    bindings = Bindings([], [], [])
    ast = parse_formula("deadlock", bindings, strategy)
    @test ast == StateConstant("deadlock")
    @test to_string(ast) == "deadlock"

    # test precedence next to brackets, functions and comparisons

    bindings = Bindings(["A"], ["l", "m"], ["a", "b", "c", "d"])
    same(level, str, bracketed) = parse_formula(str, bindings, level) == parse_formula(bracketed, bindings, level)
    @test to_string(parse_formula("a + b * (c + d)", bindings, expression)) == "(a)+((b)*((c)+(d)))"
    @test same(expression, "a - b / (c + d)", "a - (b / (c + d))")
    @test same(expression, "a + b * -c", "a + (b * (-c))")
    @test same(expression, "a + b * sin(c)", "a + (b * (sin(c)))")
    @test same(expression, "a + b * min(c, d) - a", "(a + (b * min(c, d))) - a")
    @test same(expression, "a * b ^ (c + d)", "a * (b ^ (c + d))")
    @test same(expression, "a - b + (c)", "(a - b) + c")
    @test same(expression, "a / b * (c)", "(a / b) * c")
    @test same(expression, "min(a + b * (c), d) * 2 + a", "(min(a + (b * c), d) * 2) + a")

    @test to_string(parse_formula("a == 1 || b == 1 && c == 1", bindings, constraint)) ==
        "((a)==(1.0))||(((b)==(1.0))&&((c)==(1.0)))"
    @test same(constraint, "a < 1 || b < 1 && (c < 1 || d < 1)", "a < 1 || (b < 1 && (c < 1 || d < 1))")
    @test same(constraint, "a < 1 || b < 1 && !(c < 1)", "a < 1 || (b < 1 && (!(c < 1)))")
    @test same(constraint, "a < 1 -> b < 1 || c < 1 && d < 1", "a < 1 -> (b < 1 || (c < 1 && d < 1))")
    @test same(constraint, "a < b + c && d < 1", "(a < (b + c)) && (d < 1)")

    # constraints are parsed before locations, which must not change the precedence
    @test same(state, "l && a < 1 || b < 1", "(l && a < 1) || b < 1")
    @test same(state, "a < 1 || b < 1 && l", "a < 1 || (b < 1 && l)")
    @test same(state, "l || a < 1 && b < 1", "l || (a < 1 && b < 1)")
    @test same(state, "a < 1 || b < 1 && (l || m)", "a < 1 || (b < 1 && (l || m))")
    @test same(strategy, "<<A>> F l && a < 1 || b < 1", "<<A>> F ((l && a < 1) || b < 1)")

    # test error handling

    @test_throws ParseError("Cannot parse tokens 'true', '&&', 'false'.") parse_formula("true && false", Bindings([], [], []), expression)
    @test_throws ParseError("Cannot parse tokens '3.0', '+', '(true)&&(false)'.") parse_formula("3 + true && false", Bindings([], [], []), constraint)
    @test_throws ParseError("Unparsed token 'F'.") parse_formula("F", Bindings([], [], []), strategy)
    @test_throws ParseError("Cannot parse tokens '14.0', '&&', 'true'.") parse_formula("14 && true", Bindings([], [], []), strategy)
    @test_throws ParseError("Cannot parse tokens '<<', 'a', ',', '>>', 'F', 'true'.") parse_formula("<<a, >> F true", Bindings(["a"], [], []), strategy)
    @test_throws ParseError("Cannot parse tokens 'true', '&&', 'var'.") parse_formula("true && var", Bindings([], [], ["var"]), strategy)
    @test_throws ParseError("Cannot parse tokens '<<>>', 'F', '<<>>G(true)'.") parse_formula("<<>> F (<<>> G true)", Bindings([], [], []), strategy)

end

"Whether two formulas have the same syntax tree."
function same(a, b, level)
    bindings = Bindings(["A"], ["l"], ["x", "y", "z"])
    return to_string(parse_formula(a, bindings, level)) == to_string(parse_formula(b, bindings, level))
end

@testset "Precedence" begin
    # A sign is weaker than a power, as in PHG
    for (text, meaning) in ("-x^2" => "-(x^2)", "-x^y^2" => "-((x^y)^2)", "x-y^2" => "x - (y^2)", "2*-x^2" => "2 * (-(x^2))",
                            "x^-y^2" => "x^(-(y^2))", "-x*y" => "(-x)*y", "-x-y" => "(-x)-y", "-(x)^2" => "-(x^2)", "x - -y" => "x - (-y)",
                            "sin(x)^2" => "(sin(x))^2", "-sin(x)^2" => "-((sin(x))^2)", "min(-x^2, y) - x" => "(min(-(x^2), y)) - x")
        @test same(text, meaning, expression)
    end
    @test !same("-x^2", "(-x)^2", expression)
    # Implications associate to the right, all other operators to the left
    a, b, c = "x > 1", "y > 1", "z > 1"
    @test same("$a -> $b -> $c", "($a) -> (($b) -> ($c))", constraint)
    @test !same("$a -> $b -> $c", "(($a) -> ($b)) -> ($c)", constraint)
    @test same("$a -> $b && $c -> $a || $b", "($a) -> ((($b) && ($c)) -> (($a) || ($b)))", constraint)
    for (first, second, third) in ((a, b, "l"), (a, "l", b), ("l", a, b), ("l", "deadlock", "l"))
        @test same("$first -> $second -> $third", "($first) -> (($second) -> ($third))", state)
        @test same("<<A>> F $first -> $second -> $third", "<<A>> F (($first) -> (($second) -> ($third)))", strategy)
    end
    @test same("x-y-z", "(x-y)-z", expression) && same("x/y*z", "(x/y)*z", expression) && same("x^y^z", "(x^y)^z", expression)
    @test same("x>-1&&!(y*-1<z)", "(x > (-1)) && (!((y * (-1)) < z))", constraint)
end

@testset "Long formulas" begin
    bindings = Bindings([], [], ["x"])
    long(n) = join(fill("(x + 1) * 2 < -x", n), " && ")
    parse_formula(long(2), bindings, constraint)
    # The effort is about linear in the length, so this takes milliseconds
    @test (@elapsed parse_formula(long(1000), bindings, constraint)) < 10
    @test parse_formula("("^200 * "x" * ")"^200, bindings, expression) == VariableNode("x")
end

end
