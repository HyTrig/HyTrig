# HyTrig fixes and regression results

24 December 2026 · Julia 1.10.10 · macOS arm64

All 25 findings from the [original review](findings.md) have corresponding changes. The three critical defects affected Boolean results. Rerun affected models, especially HGT models with comparisons near equality. The revised [HGT rules](../README.md#hgt-comparison-and-decision-rules) use one rounding of the difference. The [PHG limits](../PHG.md) can produce an explicit inconclusive result.

## Model checking and arithmetic

| Severity | Before | Change and verification |
|---|---|---|
| Critical | PHG returned true for two false queries when checked together. | Retain the guard in the substitution key. Both orders, separate calls, strict and weak inequalities, and a fixed negative coefficient pass [16 assertions](../test/test_phg.jl). |
| Critical | The one-jump example reported depth −9223372036854775806 and lost the winning action. | Calculate in arbitrary precision, apply the step cap, then range-check the induction depth. The capped case returns depth 1 and true/false. The unrepresentable uncapped and direct-limit cases return `too_complex`. |
| Critical | Independent rounding disagreed with event search. Three new crossing tests failed. | Both evaluators round the difference. Search brackets both sides of the two half-unit boundaries. All [12 checks](../test/test_hgt.jl) pass, including a strict interval only 0.00001 wide and a trigger before the horizon. The constant difference 0.00004 remains equal. |
| High | A jump computing 1/0 could prove a goal. | Reject nonfinite intermediate values, including inside a larger expression. Tests cover jumps, guards, triggers, flows, invalid powers, initial values and direct comparisons. |
| High | Repeating an action after 0.00005 seconds failed. | Track the time of each agent/action pair along the path. Repeats above and below 0.00001 and a repeat separated by two shorter intervals behave as specified. |
| High | Two enabled edges with the same decision could give a winning answer. | Report ambiguity when both are enabled. A repeated label with disjoint guards still works. |
| High | A game with zero edges inherited one from a previous game. | Both constructors create game-local locations and rebind their edges. Tests check both games after reuse. |
| Medium | A divergent first choice masked a winning alternative. | A failed branch matters only if it could affect the decision. Both orders pass for the coalition and opponent, including invalid jumps. An immediate winning move also works when initializing the flow fails. Cancellation propagates. |

## Files, editors and examples

| Severity | Before | Change and verification |
|---|---|---|
| High | The PHG editor replaced a misspelled guard with true. | Share structural validation with the parser. [Editor tests](../test/test_phg_gui.jl) check five misspellings and preserve the open model on failure. Draft formulas remain editable. |
| High | Renaming a location also renamed a matching action. | Carry the declaration kind through QML and Julia. Tests cover action names shared with locations, agents and variables. |
| High | Volleyball receivers checked their own outgoing targets and divided by zero at the destination. | Use the incoming throw's recorded target and complementary move guards. [Generator tests](../test/test_example_scripts.jl) confirm stationary and displaced receivers. Existing published JSON examples are unchanged. |
| Medium | An injected write error left only partial content. Native close lacked a save prompt. | Write and close a same-directory temporary file before replacement. The original survives a simulated failure. Offscreen tests exercised close, cancel and discard. Atomic replacement does not guarantee power-loss durability. |
| Medium | HGT lost the bouncing-ball description. | Preserve descriptions through load and save, then clear them with the model. [Round-trip checks](../test/test_hgt_gui.jl) cover both. |
| Medium | A numeric flow of 0.000001 failed as an undeclared exponent marker. | Accept finite standalone numeric literals in the parser and editor. Quoted, unquoted and exponential forms pass, and undefined initial values are rejected. |

## Performance and resource limits

| Severity | Before | Change and verification |
|---|---|---|
| High | A degree-12,000 probe ran without a limit. Multiplication ignored an expired deadline. | Check degree and recursive work, skip zero rows and poll deadlines. The million-degree nested power returns `too_complex`. [Tests](../test/test_real_arithmetic.jl) cover sparse and dense products, scaling and cancellation. The baseline used smaller powers to avoid runaway work. |
| High | Product signs recomputed both orientations of each suffix. | Cache by suffix and sign, with checkpoints. A 17-factor probe dropped from 390,097,472 to 220,128 allocated bytes. |
| Medium | Progress search continued after all starts were impossible. Cycle discovery rescanned every edge. | Stop on all-false results, enforce deadlines and use forward/reverse adjacency. A two-location probe with 1,000 moves dropped from 43,243,384 to 248,440 allocated bytes. |
| Medium | Each action scanned all outgoing edges and evaluated enabled jumps twice. | Index edges by location and decision, preserve action order and reuse the checked successor. A 500-action probe returned the same 500 children with 1,047,712 allocated bytes, down from 106,059,632. |
| Medium | A varying divisor gave an unbounded derivative even on smooth subintervals. Subdivision could not yield. | Use a constant truncated quotient where the interval proves one, and poll every 1,024 subdivisions. [Tests](../test/test_hgt.jl) cover smooth and discontinuous cases and cancellation. |
| Medium | Polling duplicated all decided game trees. | Keep raw trees for export and create viewer layers on demand. Tests check that all trees start unopened and navigation and export still work. |
| Low | A warmed bouncing-ball solver step allocated 496 bytes. | Reuse interpolation buffers and multiply in place. The same step allocated 0 bytes. |

Allocation figures are local measurements after compilation. They exclude one-time setup such as construction of the per-query edge index.

## Tests, API and maintenance

| Severity | Before | Change and verification |
|---|---|---|
| Medium | A failed smoke workflow exited successfully. | Require the exact PHG and HGT answers and an explicit success signal. An intentional wrong answer in a temporary copy exited 1. The unmodified workflow exited 0. |
| Medium | A wrong Boolean passed the benchmark check, and a failed bound produced no rows. | Use structured measurements and independent expected answers. [Regression tests](../test/test_benchmark.jl) reject reversed answers and emit two rows on a forced timeout. |
| Medium | The documented game-level jump bound raised a method error. | `jump_bound(game, conditions; timeout=120)` now returns the bound or a structured failure. Tests cover success, invalid timeouts and expiry. |
| Low | PHG solver tests loaded Qt, and the parser repeated one example three times. | Separate the editor tests. The parser now checks universal always and empty-coalition deadlock syntax alongside existential eventually. |

## Verification

All 11 Julia test files passed with 1,991 assertions. The [focused reproducer](reproduce.jl) also checks all 11 expected outcomes. The Qt suites and workflow ran offscreen outside the sandbox because Qt aborted its CPU feature check inside it.

The benchmark emitted 24 rows matching the checked-in result statuses. All 18 expected Boolean answers matched. With 40 seconds shared per larger game, `water_tank` returned one `too_complex` and two timeouts. All three `alarm_relay` queries timed out. Those six answers remain inconclusive. The numerical HGT solver has no general exactness guarantee. These checks do not establish correctness for every model or every platform.

Run from the HyTrig directory.

```sh
for f in test/test_*.jl; do julia --project=. "$f" || exit 1; done
julia --project=. review/reproduce.jl
QT_QPA_PLATFORM=offscreen julia --project=. hytrig_gui.jl --smoke-test
julia --project=. benchmark/phg.jl
```
