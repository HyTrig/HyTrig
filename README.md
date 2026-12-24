# HyTrig: A Model Checker for Bounded Hybrid Games

**HyTrig** is a high-performance **model checker and simulation tool** for the
verification and analysis of **bounded hybrid games**.

It provides a practical toolchain for specifying and analysing hybrid game
models against properties expressed in **Alternating-time Temporal Logic (ATL)**
extended with real-valued constraints (**Hybrid ATL**).

HyTrig implements a novel model-checking algorithm for **Hybrid Games with
Triggers (HGT)**, which incorporates the agents' rationale directly into the
model to make the verification of bounded scenarios decidable.

**Polynomial Hybrid Games (PHG)** have the same structure without triggers. Initial
valuations, invariants, flows, guards and jumps are polynomial constraints with
exact rational constants, and agents may act at any time. The checker implements
the algorithm that is proved correct in Lean in the sibling `TimeBoundedGames`
directory. It decides the real arithmetic exactly in Julia and needs no other program.
See the [PHG guide](PHG.md) for syntax, the algorithm, proofs and measurements.

The tool is implemented in the [**Julia**](https://julialang.org) programming
language and runs on Linux, macOS, and Windows.

## ⚙️ Installation

HyTrig is a Julia-based tool. To get started, first install the Julia
programming language.

**1. Install Julia.**
Download and install Julia from the official website:
[https://julialang.org/downloads/](https://julialang.org/downloads/)

**2. Select the correct Julia version.**
HyTrig targets **Julia 1.10**. Using [`juliaup`](https://github.com/JuliaLang/juliaup),
run:

```bash
juliaup add 1.10
juliaup default 1.10
```

**3. Install the dependencies.**
From the project root, instantiate the package versions pinned in
[`Manifest.toml`](Manifest.toml).

```bash
julia --project=. -e 'using Pkg; Pkg.instantiate(); Pkg.precompile()'
```

HGT and PHG need nothing else. The Docker image below provides the same environment.

## 🚀 Usage

HyTrig can be run using either a command-line interface (CLI) or a graphical
user interface (GUI).

### Command-Line Interface (CLI)

Start the CLI and follow the text-based prompts to select a model and evaluate
its queries:

```bash
julia hytrig_cli.jl
```

The CLI lets you browse the bundled [`examples/`](examples/) directory (or type
an arbitrary file path) and dispatches on the file's `game_type`. For an HGT model
(`"HGT"`) it runs every query declared in the model, prints a per-query summary
with timing information, and optionally writes the resulting evaluation trees to
a Markdown log under `logs/`. A query is `inconclusive`, with the reason, if its
answer depends on a flow that the solver cannot follow, e.g. because it has no
solution up to the time bound. For `"PHG"` the CLI prints each formula and its
answer or diagnostic. A path argument skips browsing.

```bash
julia --project=. hytrig_cli.jl examples/phg/jump.json
```

### Graphical User Interface (GUI)

Launch the GUI to define game models visually, specify Hybrid ATL properties,
inspect models, and explore generated game trees:

```bash
julia hytrig_gui.jl
```

The GUI requires a working desktop display environment. Its game type selector
switches between the HGT editor and a PHG editor with the same tabs, except
that a PHG has no triggers. PHG fields accept only polynomial syntax and
keep numbers exact. See the [PHG guide](PHG.md) for details.

Games are verified in the background; the Queries tab shows the progress, and a
running HGT verification can be cancelled there. Results disappear once the game
changes. Renaming or removing an agent, action, location or variable updates the
edges, triggers, flows and jumps that refer to it. Formulas are not rewritten, but
those that mention an old name are marked as invalid.

## 📝 HGT models

An HGT model is a JSON file. Start from an example such as
[`bouncing_ball.json`](examples/hgt/small_examples/bouncing_ball.json).

| Field | Value |
|---|---|
| `game_type` | `"HGT"` |
| `agents`, `actions` | Arrays of `{"name"}` |
| `variables` | Array of `{"name", "expression"}`. An initial value may use the variables before it |
| `triggers` | Array of `{"agent", "trigger"}` |
| `locations` | Array of `{"name", "initial", "invariant", "flow"}`, exactly one is initial |
| `edges` | Array of `{"source", "target", "agent", "action", "guard", "jump"}` |
| `queries` | Array of `{"formula"}` |
| `termination_conditions` | Object with `time_bound`, `max_steps` and `state_formula` |

A flow or jump is an array of `{"variable", "expression"}` with at most one entry
per variable. Variables without an entry are constant or keep their value. The
entries of a jump are carried out in order, so a later one sees the new values of
the earlier ones. The whole file is checked before the first query, and an error
names the element that is wrong, for example an undeclared agent of an edge.

Names consist of letters, digits and underscores and start with a letter. An agent,
a variable and a location must not share a name. Keywords such as `F`, `G`, `min`,
`sin`, `true` or `deadlock` are no names.

Formulas of HGT and PHG use the same syntax:

- Operators bind, from strong to weak: `^`, the sign `-`, `*` `/` `%`, `+` `-`,
  comparisons, `!`, `&&`, `||`, `->`. So `-x^2` is `-(x^2)`.
- `->` associates to the right, so `a -> b -> c` is `a -> (b -> c)`. All other
  operators associate to the left.
- Spaces are optional, also between operators, as in `x>-1` or `a&&!b`.
- HGT expressions also have `%`, `abs`, `min`, `max`, `sin`, `cos`, `tan` and `cot`.

`deadlock` holds if time cannot pass and no agent can take an action. This is also the
case at the instant at which the play ends.

### HGT comparison and decision rules

For a comparison `left op right`, HyTrig rounds `left - right` once to four
decimal places, then compares the result with zero. Ties round to even. For
example, a difference of 0.00004 counts as equal and 0.00006 counts as
positive. This replaces independent rounding of the operands and can change
answers near a boundary. The event search checks both sides of each rounding
threshold. Numerical integration still uses floating-point approximations.

An agent may repeat an action once at least 0.00001 seconds have elapsed
since its previous use by that agent. Distinct edges may carry the same
decision if at most one is enabled at a time. An overlap encountered during
verification makes the check inconclusive.

Undefined arithmetic and unreliable flows make the affected branch
inconclusive. A winning coalition action or a refuting opponent action can
still decide a query when the failed branch cannot affect the answer.

## 📂 Examples

The [`examples/`](examples/) directory contains ready-to-run HGT models grouped
by scenario:

- [`examples/hgt/small_examples/`](examples/hgt/small_examples/) — small models
  (e.g. a bouncing ball, a player in the middle) that run quickly on most modern
  computers and are a good starting point.
- [`examples/hgt/cop_robber/`](examples/hgt/cop_robber/),
  [`examples/hgt/highway/`](examples/hgt/highway/), and
  [`examples/hgt/volleyball/`](examples/hgt/volleyball/) — larger, more complex
  scenarios.
- [`examples/scripts/`](examples/scripts/) — Python 3 generators for the three
  larger scenarios. `--help` lists their options, such as the number of cops, cars or
  players. HyTrig itself does not need Python.
- [`examples/phg/`](examples/phg/) contains the polynomial jump example and four
  games with a verified minimum time between moves.

## 🐳 Docker

A [`Dockerfile`](Dockerfile) provides a self-contained environment based on the
official `julia:1.10-bookworm` image, with all system libraries needed by the
Qt6-based GUI preinstalled. It installs the package versions pinned in
[`Manifest.toml`](Manifest.toml).

```bash
# Build the image
docker build -t hytrig .

# Run the CLI (default entry point)
docker run -it --rm hytrig
```

Running the GUI from the container requires an X server on the host:

```bash
# macOS (XQuartz with "Allow connections from network clients" + `xhost +localhost`)
docker run -it --rm -e DISPLAY=host.docker.internal:0 hytrig julia hytrig_gui.jl

# Linux
docker run -it --rm -e DISPLAY=$DISPLAY -v /tmp/.X11-unix:/tmp/.X11-unix hytrig julia hytrig_gui.jl
```

## 🧪 Tests

The [tests](test/) include tokenizer, formula, parser, real arithmetic, model checking,
command-line, example generator and GUI callback checks.

```bash
julia --project=. test/test_formula_parser.jl
```

To run all of them:

```bash
for f in test/test_*.jl; do julia --project=. "$f" || break; done
```

To drive the editors themselves without a display:

```bash
QT_QPA_PLATFORM=offscreen julia --project=. hytrig_gui.jl --smoke-test
```

## 📄 License

HyTrig is released under the terms of the [CC0 1.0 Universal](LICENSE) public
domain dedication.

## 📚 Citation

If you use HyTrig in your research, please cite it. Citation metadata is provided
in [`CITATION.cff`](CITATION.cff):

> Hamarneh, Q., Maas, M., & Schwammberger, M. *HyTrig*.
> DOI: [10.5281/zenodo.21519099](https://doi.org/10.5281/zenodo.21519099)
