# Polynomial hybrid games in HyTrig

## Installation

Install Julia 1.10 and the packages as described in the [README](README.md). From HyTrig run

```sh
julia --project=. hytrig_cli.jl examples/phg/jump.json
julia --project=. hytrig_gui.jl
```

The checker is written in Julia, including the exact real arithmetic. It needs no
other program.

## The game

A polynomial hybrid game is a tuple

```text
(locations, initial_location, initial_valuation, agents, actions, edges)
```

as `PHG_Game` in [phg.jl](src/hybrid_games/phg/phg.jl). It has the shape of an
HGT without triggers, and it uses the same constraint and formula types.

* The **initial valuation** assigns a polynomial constraint to each variable. A
  constraint may mention other variables, e.g. `y == x^2`. All constraints hold
  initially, and a query is true if it holds for every such valuation.
* A **location** has an invariant and a flow. In the flow, every variable
  denotes its rate, e.g. `x*y == 1 && x > 0`.
* An **edge** has a source, a target, a guard, a decision (agent and action) and
  a jump. In the jump, `x` is the value before and `x'` the value after it, e.g.
  `x' == x^2 + 1/3`. A variable that does not occur primed keeps its value.

Invariants, flows, guards and jumps are Boolean combinations of polynomial
comparisons. Empty means true. The termination conditions and the queries are
not part of the game. They are passed to the model checker separately, as for HGT:

```julia
include("src/hgtmc.jl")
using .HgtMc
game, termination_conditions, queries, texts = parse_phg_game("examples/phg/jump.json")
answer, report, time = check_query(game, termination_conditions, queries[1])
answers, report, time = check_queries(game, termination_conditions, queries; timeout=120)
```

### Semantics

1. On entry to a location the environment announces one rate vector that
   satisfies the flow. It stays constant until the next jump. Time can pass
   as long as the invariant holds.
2. Every agent then picks a delay and one of its actions that is enabled after that
   delay, or waits. Agents may always wait.
3. The earliest action is taken. If several actions are tied, or several edges or
   jump results are possible, the outcome is adversarial.
4. The jump leads to a valuation that satisfies the jump constraint and the
   invariant of the target. The next residence begins.

`<<A>> F ψ` means that the agents in A have a strategy such that ψ holds at some
visited instant of every play, whatever the other agents and the environment do.
`<<A>> G ψ` requires ψ at every visited instant. `[[A]] F ψ` and `[[A]] G ψ` mean that
the agents outside A have no strategy to prevent the property. Strategies see the
location, valuation, announced rate, remaining time and remaining steps.

All instants of a residence are visited, including its entry and the instant
before a jump. The entry is visited even if the invariant fails there.
`deadlock` holds at an instant if time cannot progress and no action is enabled.
In a query without a strategy it means that this is the case for every rate.

### Termination conditions

| Field | Meaning |
|---|---|
| `time_bound` | Required. A play ends at this time. |
| `max_steps` | Optional. A play ends after this number of jumps. The state reached by the last jump is still visited, but no time passes in it. |
| `state_formula` | Optional. A play ends at the first instant that satisfies the formula. This instant is still visited. |
| `min_time`, `moves` | Optional. Does not end plays, see below. |

A play ends before a simultaneous jump in all cases. Prefer closed state formulas
such as `x >= 1`. An open one such as `x > 1` has no first instant if it becomes
true continuously. The play then ends at the boundary x = 1 and never visits x > 1.

The checker needs a bound on the number of jumps. `max_steps` provides one.
Otherwise it uses a minimum time ε:

* `min_time` alone claims that every cycle takes at least ε, i.e. every return to
  a location, from any valuation.
* `min_time` with `moves` N claims that any N consecutive jumps take at least ε. This
  also covers games with a zero-time cycle, such as the [clock](examples/phg/clock_game.json).
* If both are missing and there is no `max_steps`, the checker computes the exact set
  of minimum cycle times and uses one of them if a positive one exists.

A claim is always verified and never trusted. If it is wrong, the result is
`invalid_min_time`. If no minimum cycle time exists, it is `unsupported`. The claims
range over all moves of the game, regardless of the initial valuation and the agents.

## Input

Start from [jump.json](examples/phg/jump.json). It gives true for reaching the
goal with x = 4/3 and false for always avoiding the goal.

| Field | Value |
|---|---|
| `game_type` | `"PHG"` |
| `description` | Optional text |
| `agents`, `actions` | Arrays of `{"name"}`, at least one agent |
| `variables` | Array of `{"name", "constraint"}` |
| `locations` | Array of `{"name", "initial", "invariant", "flow"}`, exactly one is initial |
| `edges` | Array of `{"source", "target", "agent", "action", "guard", "jump"}` |
| `termination_conditions` | Object with the fields above |
| `queries` | Array of `{"formula"}` |

Constraints may be left out and are then true. Unknown fields are rejected, so
a misspelled field is never ignored. Names begin with a letter, followed by letters,
digits or underscores. Agents, variables and locations have different names.
`true`, `false`, `deadlock` and `Deadlock` are reserved. Different agents may
use the same action name.

```text
term       = numeral | variable | (term) | +term | -term
           | term + term | term - term | term * term | term / numeral
           | term ^ unsignedInteger
constraint = true | false | term comparison term | (constraint) | !constraint
           | constraint && constraint | constraint || constraint | constraint -> constraint
comparison = < | <= | == | != | >= | >
state      = constraint extended with location names and deadlock
query      = state | <<agents>> F state | <<agents>> G state
                   | [[agents]] F state | [[agents]] G state
```

Operators have their usual precedence, from `->` over `||`, `&&` and comparisons
to powers, and `->` associates to the right. An exponent is at most 1000, and a power of
constants must not have more than a million binary digits. Numbers such as `1`, `-0.25`, `1.23e-4` or `3/7` are exact rationals, also
as JSON numbers. The agents of a coalition are separated by commas or spaces.
Transcendental functions, division by variables, nested strategies and flows
that depend on the current valuation are rejected.

### Files in the previous format

Files with triggers are rejected. To convert one, drop the triggers, list actions
at the top level, turn the initial region into variable constraints and choose
one initial location. Turn resets, `writes` and `relation` into one jump constraint,
and `certificate` with `epsilon` into `min_time`.
Dropping triggers can change answers, because agents may now act at any enabled
instant or wait.

## Graphical interface

Select **Polynomial Hybrid Game**. The tabs are those of the HGT editor without
triggers. Every field is checked with the PHG parser as you type, and numbers are
kept as text, so they are never rounded. Renaming or removing an agent, action or
location updates the edges. Formulas that mention an old name are marked invalid.
A game with invalid fields can be saved as a draft. Verify runs in the
background. The timeout in the Queries tab limits the whole check. Results disappear once the game changes. There is no game tree for PHG.

## Model checking algorithm

```text
bound  if min_time is given: verify it
       else if max_steps is missing: compute all minimum cycle times; if a positive one
            exists, take a rational ε among them that makes floor(time_bound / ε) smallest
       H = K * (floor(time_bound / ε) + 1) with K = moves, or K = number of locations for cycles
       H = max_steps if there is no ε, and the minimum of both if there are both

query  state query    evaluate at the initial location
       [[C]] op ψ     negation of <<all agents except C>> dual(op) !ψ
       <<C>> op ψ     W[H+1] below
       decide: for all v, initial_valuation(v) implies the query at (initial_location, v, time_bound)

W[0] = false
W[m+1](location, v, b, k) =                       b time and k steps remain
  for all announced rates r
    if k = 0 or the state formula holds everywhere here: Segment(0)
    else there is a delay t such that
      1. t = b and Segment(b), or an action of C is enabled at t < b, the play still runs
         at t, and every result w of each of its edges e satisfies Next(t,e,w)
      2. for all u <= t with u < b at which the play still runs,
         every result w of each edge e of an opponent enabled at u satisfies Next(u,e,w)

Segment(u)   = ψ at some (F) or all (G) instants visited up to u
Next(u,e,w)  = Segment(u) or/and W[m](target(e), w, b-u, k-1)      or for F, and for G
```

A coalition needs only one common delay, since only its earliest action matters, and
an opponent needs only one edge at a time. This is why neither combinations of
decisions nor triggers have to be enumerated: every edge occurs once per stage.
Location names are evaluated while the formula is built. A stage whose result is
already determined by them ends the recursion.

### Real arithmetic

Every quantifier is eliminated as soon as it is introduced. A stage W[m] is a
quantifier-free formula over the valuation v and the remaining time b for each
location. Later stages substitute it instead of repeating it, and formulas are shared,
so every continuation is stored once. The step depends on the remaining steps only
through whether none is left, so a stage that equals the previous one is final.
There is no discretization of time and no number is rounded.

The elimination in [src/real_arithmetic](src/real_arithmetic/) works as follows.

* Integers are machine words until they overflow, then big integers. Polynomials
  are stored once with their factors. Atoms state signs of square-free factors.
* A variable of degree at most two is eliminated by virtual substitution (Loos and
  Weispfenning). Only roots at which an atom can become true are tested, and an
  equation in the variable is used first.
* Higher degrees use the sign tables of Cohen and Hörmander, one conjunction at a
  time. Formulas in a single variable are solved by isolating real roots with
  Sturm sequences.
* A stage only needs to be correct where it is used: for 0 ≤ b ≤ `time_bound`, and for
  values that every edge into its location allows, e.g. a clock that all of them reset. This
  context prunes case distinctions, and a variable that it fixes, such as a rate given
  by an equation, is substituted.
* Stage m is only computed for the locations that a play can enter with H + 1 - m jumps, and
  the last stage only for the initial location, the initial valuations and b = `time_bound`.
* Formulas are simplified with interval bounds and minimized with an exact simplex.
* The tables of shared formulas and cached results are bounded. Formulas that no later
  stage needs are removed, and a computation that needs too many ends as `too_complex`.

The model checker only rewrites formulas into equivalent ones before elimination. A
convex invariant, a conjunction of affine comparisons other than ≠, holds on a segment
iff it holds at both ends. In the progress check the rate r and the delay t are both
existential, so they are replaced by the displacement y = t r, with the rate
constraint homogenized for t > 0. This keeps linear games linear.

### Correctness and decidability

The algorithm is written and proved in Lean. Names are relative to `Games.PHG.Model`.

| Step | Theorem in [Model.lean](../TimeBoundedGames/Games/PHG/Model.lean) or [Check.lean](../TimeBoundedGames/Games/PHG/Check.lean) |
|---|---|
| The stages W are exactly the winning states of the play semantics | `stage_correct` |
| One common delay replaces all joint decisions | `good_iff_move` |
| The formula of a query is true iff the game satisfies the query | `sentence_correct` |
| H bounds the number of jumps | `depth_bounded` |
| Answers are correct for every solver with correct replies | `checker_correct` |
| Every query is decidable if `max_steps` is given | `steps_decide` |
| Every query is decidable if a minimum cycle time exists | `cycles_decide` |

The Julia checker follows [Check.lean](../TimeBoundedGames/Games/PHG/Check.lean) in
[stages.jl](src/model_checker/phg/stages.jl). It replaces the search for a minimum cycle
time by the exact computation above. Any valid minimum time gives the same answers by
`depth_bounded`, and the one chosen is verified like a claim. That check only follows cycles
that do not visit their first location in between, since any other return contains a shorter
one that takes at most as long. The parser, the
translation, the real arithmetic and the GUI are tested but not verified.
[test_real_arithmetic.jl](test/test_real_arithmetic.jl) compares every elimination on
random formulas with root isolation at rational points.

`check_query` returns true, false or a `PHG_Failure` with status `unsupported`,
`invalid_min_time`, `timeout`, `too_complex` or `error`. A failure never means false.
`too_complex` covers excessive case splits, formula size, coefficient growth,
polynomial work and jump depths that cannot fit in the induction counter.
Dense polynomials allow degree 10,000 per variable. Each product has a budget
of 1,000,000 coefficient operations, including recursive products. The checker
computes the time horizon with arbitrary-precision integers, applies any
`max_steps` cap and checks that the depth plus one fits in an `Int`.
`jump_bound(game, conditions; timeout=120)` returns the bound or a
`PHG_Failure` without running the queries.

The default limit is 120 seconds for all queries of a game together. The
algorithm terminates on every supported input, but it may exceed any practical limit.
Without `max_steps` and without a minimum time there is no answer in general.

## Worst-case cost

Let H be the depth, L the number of locations, E the number of edges and Eⱼ the number
of edges that leave location j. A stage refers to the previous one once per edge, so its
formula before elimination has size

```text
sₘ₊₁ ≤ P + max Eⱼ · sₘ
```

for a polynomial P in the size of the game, since shared parts are stored once. Every
stage eliminates a fixed number of variables: the rates, the delay, an opponent's delay,
the values after a jump and instants within a residence, at most 3d + 7 in all for d
game variables. Virtual substitution can multiply the number of atoms by the number of
test points and double degrees, and sign tables are exponential in the number of
polynomials. Real quantifier elimination is doubly exponential in the number of
quantifier alternations in the worst case (Davenport and Heintz), so there is no
polynomial bound for H stages. In practice games whose winning sets stay linear are fast,
and the sizes grow once degrees exceed two. The progress check eliminates up to L moves
for each location on a cycle, or `moves` moves with a minimum time.

## Validation and measurements

From HyTrig run

```sh
for f in test/test_*.jl; do julia --project=. "$f" || break; done
printf 'n\n' | julia --project=. hytrig_cli.jl examples/hgt/small_examples/bouncing_ball.json
QT_QPA_PLATFORM=offscreen julia --project=. hytrig_gui.jl --smoke-test
/usr/bin/time -l julia --project=. benchmark/phg.jl > benchmark/results.csv 2> benchmark/resources.txt
```

The last command uses macOS time. Use GNU time -v on Linux.
[test_phg.jl](test/test_phg.jl) compares small games with known answers without
loading Qt. [test_phg_gui.jl](test/test_phg_gui.jl) checks the editor. The
benchmark validates known answers and emits one CSV row per query, including
when computing the shared bound fails.

[Measured data](benchmark/results.csv) and [resource counters](benchmark/resources.txt)
come from [this harness](benchmark/phg.jl) on 2026-12-24 with Julia 1.10.10 on an Apple M2
Pro, one run each. All 16 queries of the harness families are decided in 1.7 seconds
together after compilation, with the same answers as the previous Lean and Z3 pipeline. The bundled examples behave as
follows, with 40 seconds per game for the last three. The peak memory was 1.4 GB.

| Example | Depth | Bound | Answers |
|---|---:|---|---|
| jump | 2 | minimum cycle time 3, computed | true, false |
| clock_game | 8 | min_time with moves, verified | true, true |
| two_rooms | 10 | min_time with moves, verified | false, false |
| water_tank | 18 | min_time with moves, verified | too_complex, timeout, timeout |
| alarm_relay | 20 | min_time with moves, verified | timeout, timeout, timeout |

The time limit is shared by the queries of a game. The third query of water_tank alone
is false after 0.1 seconds. The minimum times are verified in well under a second. The stages
of water_tank are linear for up to four jumps, where its first two queries are true after 0.2
seconds each. Then they become nonlinear, which is where the time goes. Use a smaller time
bound or `max_steps` to explore water_tank and alarm_relay.
