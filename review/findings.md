> Historical snapshot before the fixes. See [current results](README.md) for the revised semantics, tests and remaining limits. Source line numbers refer to the original working tree.

# HyTrig code review

24 December 2026 · Julia 1.10.10 · macOS arm64 · HyTrig working tree based on `d433eb3`

**Three confirmed defects can change Boolean answers for valid models.** Resolve the first three findings before relying on the affected results. Existing regression tests and the bundled PHG benchmark missed all three. The Lean proof of the PHG algorithm does not cover the Julia arithmetic implementation or machine integer overflow.

The review covered the current tracked and untracked Julia source, QML, command line, generators, examples, tests, benchmark harness, project files and Docker configuration. The HGT semantics were checked against the bundled paper and the PHG behavior against [PHG.md](../PHG.md). Third-party installations, historical logs and generated binaries were outside the code review. I did not build the Docker image, exercise every native GUI interaction, or exhaustively solve every bundled game.

The 25 open findings comprise 3 critical, 9 high, 11 medium and 2 low severity issues. The changes applied and test results are listed at the end.

Run the [counterexamples](reproduce.jl) from the HyTrig directory with `julia --project=. review/reproduce.jl`. The script prints expected and observed results. It does not edit models or run as part of the regular suite. Findings below are ordered by severity within each category. Entries marked **observed** were reproduced locally. Other entries describe risks identified by inspection.

## 1. Model checking and arithmetic

### Critical · PHG can prove a false proposition, depending on query order · observed

[elimination.jl, lines 36 and 177–190](../src/real_arithmetic/elimination.jl#L177). Virtual substitution deduplicates test points by their coordinates and infinitesimal offset. Two occurrences of the same root can require opposite signs of a coefficient. The first occurrence suppresses the other even where the first guard is false.

For unrestricted initial `x,y`, the following state query is false at `x = -1/2, y = -1`.

```text
!(((x*y > 1 && x > 10) || (x*y < 1 && x < 0)) && x < 1 && y < 0 && y > -2 && y < -1/2)
```

The checker returned **true**. Swapping the disjuncts yielded **false** in isolation and **true** when run after the original. Both use the root `1/y`. With `y = -1`, root isolation finds a witness between −1 and 0, while eliminating x first loses that interval.

Include the guard identity in `_key` or union the guards of identical points before substitution. Adding `t.guard.id` in a temporary copy produced false for both queries in the batch and for the second query alone. Add regression tests for both orders, strict and weak inequalities, and specialization before versus after elimination.

### Critical · PHG can silently skip required jumps · observed

[phg_checker.jl, lines 55–57 and 79–91](../src/model_checker/phg/phg_checker.jl#L55) and [stages.jl, lines 407–431](../src/model_checker/phg/stages.jl#L407). The horizon calculation converts to a machine integer before adding one, multiplying and applying the step limit. Overflow can yield a negative depth and skip the backward induction.

In [jump.json](../examples/phg/jump.json), add `min_time = "1/2305843009213693952"` and `max_steps = 1`. There are no cycles and one jump suffices. The reported depth was **−9223372036854775806**, and the first answer changed from true to false. The same failure occurred without the step limit.

Compute the bound in `BigInt`, apply any step cap first, and reserve room for `depth + 1` before converting to `Int`. Check the direct `max_steps` path too. A temporary copy returned depth 1 and the expected answers with the cap, and `too_complex` for the unrepresentable uncapped bound.

### Critical · HGT misses changes in rounded comparisons · observed

[time_to_trigger.jl, lines 31–40 and 285–333](../src/model_checker/hgt/time_to_trigger.jl#L285) and [evaluation.jl, lines 48–63](../src/hybrid_games/evaluation.jl#L48). The event search follows the difference of the operands. The evaluator rounds each operand independently. The difference can be constant while the rounded comparison changes.

With `x(0) = 0`, derivative 1 and time bound 1, `<<A>> F x != x + 0.00004` returned false. At time 0.00002 the sides round to 0 and 0.0001. The corresponding always-equal query returned true. The same event machinery drives triggers, invariants and termination.

Choose one comparison rule for both paths. Preserving the documented semantics requires considering rounding boundaries for each operand. If a change cannot be excluded reliably, return an inconclusive result. Simply shrinking the integration step cannot guarantee detection.

### High · HGT accepts undefined arithmetic as a successful move · observed

[evolution.jl, lines 34–40](../src/model_checker/evolution.jl#L34), [transitions.jl, lines 21–35](../src/model_checker/hgt/transitions.jl#L21). Initial values are checked for finiteness, but a jump assigning `x = 1/0` passes a true target invariant and satisfies `<<A>> F x > 10`. A valuation with infinity is outside the stated real-valued model. Handle undefined operations consistently across jumps, guards, constraints and flows. Include the offending edge or expression in a diagnostic.

### High · HGT suppresses genuinely separated actions · observed

[model_checking.jl, lines 73–88](../src/model_checker/hgt/model_checking.jl#L73). The bundled paper specifies a minimum separation of 0.00001 for repeated actions. The code retains a set of decisions across every consecutive interval of at most 0.0001. A clock with derivative 20000 triggers at 1, resets and increments a counter. The second identical action is blocked after 0.00005 seconds, so reaching counter 2 returns false. Several short intervals also accumulate without expiring earlier decisions. Confirm the intended rule, document it, and track elapsed time per decision.

### High · HGT silently resolves ambiguous decisions · observed

[transitions.jl, lines 43–50](../src/model_checker/hgt/transitions.jl#L43) and [model_checking.jl, lines 260–274](../src/model_checker/hgt/model_checking.jl#L260). The paper assumes at most one enabled edge per agent and action at a configuration. With two enabled `A/go` edges to different locations, the coalition can effectively select the winning edge. Reject overlaps when encountered or explicitly define how to resolve them. Do not reject all repeated labels, since the cops-and-robber examples use disjoint guards.

### High · Reusing locations can mix games · observed

[HGT constructor](../src/hybrid_games/hgt/hgt.jl#L101) and [PHG constructor](../src/hybrid_games/phg/phg.jl#L84). Both append edges into caller-owned locations. Constructing another game with the same location objects mutates the first game's adjacency lists. An HGT built with the bouncing-ball locations and no edges still returned the original bounce edge as enabled. PHG compiles its separate edge vector. Keep adjacency per game or enforce exclusive ownership. Clearing shared lists would also mutate prior games.

### Medium · HGT can abandon a winning action because an earlier branch failed · observed

[model_checking.jl, lines 241–279](../src/model_checker/hgt/model_checking.jl#L241). A coalition can jump directly to the goal or enter an unrelated divergent flow. Trying the divergent branch first returns inconclusive. Reversing the action order returns true. Propagate an unknown branch only if the remaining choices cannot decide the result. Preserve cancellation separately.

## 2. Model files, editor and examples

| Severity | Finding and evidence | Recommended change |
|---|---|---|
| High | **Observed.** [PHG editor import](../gui/phg/phg_functions.jl#L131) bypasses the [file schema checks](../src/game_parser/parse_phg_game.jl#L32). Changing `guard` to `gaurd` in the jump example fails in the CLI but loads in the editor with guard `true`. Verification then checks a different model. | Share structural validation before updating the editor. Keep support for draft formulas. |
| High | **Observed.** [PHG rename and removal](../gui/phg/phg_functions.jl#L65) apply by string across all four edge fields. A valid imported model can name both an action and a location `goal`. Renaming that location to `finish` also changes the action to `finish`. | Pass the entity kind through the QML callbacks, as HGT does. Test each allowed name collision. |
| High | [Volleyball triggers](../examples/scripts/generate_volleyball.py#L229) use the receiving team's own throw targets, which are across the net. The [move jump](../examples/scripts/generate_volleyball.py#L339) instead heads for the incoming ball's target. It also divides by zero if the receiver is already there. The default one-player, one-target layout places the receiver at that target. | Confirm the intended stopping rule. Test the incoming target and handle zero displacement explicitly. |
| Medium | [GUI writes](../gui/gui_functions.jl#L39) truncate the destination before the write finishes. A disk or process failure can destroy a saved model. The [window](../gui/qml/GUI.qml#L136) prompts on menu exit but has no equivalent close handler for native window closure. | Use a same-directory temporary file and atomic replacement. Route window closure through the save decision once. |
| Medium | **Observed.** [HGT load and serialization](../gui/hgt/hgt_functions.jl#L144) discard `description` from the bouncing-ball example. The existing round-trip test compares only checker inputs. | Preserve the description and test metadata across load, save and clear. |
| Medium | **Observed.** [HGT input conversion](../src/game_parser/parse_hgt_game.jl#L34) stringifies JSON numbers, but the [tokenizer](../src/parser/formula_parser/tokenizer/tokenizer.jl#L149) only accepts ordinary decimals. An unquoted flow of 0.000001 failed because the parser treated the exponent marker as an undefined variable. The GUI also validates initial expressions differently from the parser's Float64 fast path. | Share numeric literal handling and add quoted and unquoted small-number cases. |

## 3. Performance and resource limits

| Severity | Finding | Impact and recommendation |
|---|---|---|
| High | [PHG polynomial powers](../src/model_checker/phg/compile.jl#L46) and [multiplication](../src/real_arithmetic/polynomials.jl#L104) | A per-exponent limit and coefficient bit checks do not bound the degree or number of intermediate terms. `(x^1000)^1000` has tiny coefficients but degree one million. Dense multiplication visits pairs of zero coefficients before it can skip them. Add degree and work limits and check the deadline inside long operations. Return `too_complex` before allocating. |
| High | [Sign expansion](../src/real_arithmetic/formulas.jl#L226) | For a strict inequality on a product of distinct odd factors, the recursion computes both sign variants for each suffix repeatedly. Sharing completed formula nodes does not avoid this exponential work. Cache the suffix and sign or compute both signs together. Include a cancellation checkpoint. |
| Medium | [PHG progress search](../src/model_checker/phg/stages.jl#L446) | `fast_runs` extends exactly `moves` times even after every start becomes impossible. In the empty-rate case the early returns in `_extend` can bypass the arithmetic deadline. Stop when all formulas are false and check the deadline each iteration. Cycle discovery also scans the entire edge list per visited location for every start. Reuse forward and reverse adjacency. |
| Medium | [HGT action expansion](../src/model_checker/hgt/model_checking.jl#L82) and [transitions](../src/model_checker/hgt/transitions.jl#L34) | Every trigger scans all outgoing edges for every action. Each enabled jump copies and evaluates its valuation twice, once for the invariant and again for the child. Index edges by decision, reuse the checked successor and retain the declared action order. |
| Medium | [HGT event search](../src/model_checker/hgt/time_to_trigger.jl#L285) | Even after the cancellation fix, one solver step can perform up to ten million interval subdivisions without yielding. A varying divisor in [remainder expressions](../src/model_checker/hgt/enclosures.jl#L148) can keep the bounds uninformative across subdivisions. Add cancellation within subdivision and tighter bounds for smooth subintervals. |
| Medium | [HGT GUI trees](../gui/hgt/hgt_functions.jl#L336) and [tree conversion](../gui/hgt/hgt_tree.jl#L158) | Polling constructs a second tree for every decided query on the UI task while retaining the original for export. Large searches can freeze the UI after verification. Construct visible branches on demand. |
| Low | [HGT step allocations](../src/model_checker/hgt/time_to_trigger.jl#L180) | Each solver step allocates an increments matrix, samples and a matrix product. Profile allocation counts and reuse integration buffers if material. |

### Benchmark observations

Two runs of [benchmark/phg.jl](../benchmark/phg.jl) agreed with the checked-in result statuses for all 24 queries. All 16 queries in the smaller families finished, as did both `two_rooms` queries. The three `water_tank` queries produced one `too_complex` and two timeouts. All three `alarm_relay` queries timed out. The 40-second budget is shared per game, so later queries may get almost no time. These are inconclusive results.

The timed smaller families took 1.85 and 3.20 seconds after the harness warmup. The second full process took 102.81 seconds with a maximum resident set of 1,214,005,248 bytes. Other checks ran concurrently during parts of these runs. Use these figures for scale only.

## 4. Tests, API and maintenance

| Severity | Finding | Recommendation |
|---|---|---|
| Medium | [Smoke workflow](../test/Workflow.qml#L81) logs failure and timeout and then calls the same quit routine as success. The [launcher](../hytrig_gui.jl#L64) does not check the outcome. | Signal an explicit success flag or failure exit code. Verify expected answer strings as well as completion. |
| Medium | [Benchmark output](../benchmark/phg.jl#L57) requires Boolean answers for the small families, but never checks which Boolean. A failure while finding a bound can also leave no query rows to export. | Compare against an independent expected-answer table, emit explicit rows for bound failures and avoid extracting metrics from human-readable logs. |
| Medium | **Observed.** [PHG API](../src/model_checker/phg/phg_checker.jl#L15) exports and documents `jump_bound(game, termination_conditions)`. The only method takes an internal `Checker`. | Provide a game-level method with consistent timeout and failure handling or document the actual interface. |
| Low | [PHG tests](../test/test_phg.jl#L2) load Qt before the parser and solver tests. The [parser tests](../test/test_parser.jl#L68) repeat the same coalition example three times. | Separate tests that require Qt and replace repeated assertions with independent cases. Add the reviewed counterexamples as regression tests when the solver changes. |

## Changes applied and verification

- HGT now rejects nonfinite bounds and diagnoses incomplete coalition formulas with the query number. Duplicate declaration checks use a set instead of repeatedly copying prefixes.
- PHG rejects blank queries, names ending in a newline, and the minimum machine integer as an exponent. Empty optional constraints and termination formulas keep their previous meanings.
- The CLI exits with code 2 for an unknown game type or EOF while selecting a game. Blank lines still reprompt, and EOF at the optional save prompt still skips saving.
- The generators reject negative bounds. The pursuit generator checks speed after rounding. Volleyball rejects nonfinite parameters and invalid gravity, reports malformed ball coordinates cleanly and emits small thresholds in decimal notation. Highway uses the same distance constant in its query and description.
- HGT tree values and times round to four digits. Long integrations now call the existing pause callback every 256 solver steps while waiting for an event. This changes the callback frequency. It leaves the integration method, event selection and strategy rules unchanged.
- Added targeted tests. All nine Julia test files passed after the changes, and the offscreen workflow logged `Workflow finished` with PHG answers true/false and HGT answers false/true/true. The background test initially passed, later failed under load and in isolation with a longest poll of 1.12 seconds, then passed in 0.9 seconds for the full test set after the callback change. No test threshold was relaxed. Qt needed to run outside the sandbox because its CPU check aborted there.
- The proposed arithmetic and horizon changes were tested only against the counterexamples in a temporary copy. No changes to PHG solving or HGT decision semantics were applied. The reproducer still shows the open failures.
