"""Generate a cops-and-robber HGT instance on a star, cycle or comb graph.

Usage:
    python gen_cop_robber.py [--graph star|cycle|comb] [--nodes N] [--cops NODE ...]
                             [--robber NODE] [--cop-speed V] [--robber-speed V]
                             [--max-steps N] [--time-bound T] [--out FILE]

Defaults: a cycle with 8 nodes, cop speed 2.5, robber speed 1, 15 steps, time bound 90.

Graphs, with nodes numbered from 0:
  - cycle: N nodes on a circle of radius 3.
  - star:  N - 1 nodes on a circle of radius 3, all connected to the last node in the center.
  - comb:  N / 2 pairs of nodes, each a tooth of length 3. The lower nodes are connected.

By default there is one cop. The robber starts opposite to it on a cycle and on the last node
of the other graphs.
"""

import argparse
import json
import math
from collections import OrderedDict
from pathlib import Path


def number(value):
    """Round to three digits and drop the fraction of integers."""
    value = round(float(value), 3)
    return int(value) if value.is_integer() else value


def circle(n):
    return [(number(3 * math.cos(2 * math.pi * i / n)), number(3 * math.sin(2 * math.pi * i / n))) for i in range(n)]


parser = argparse.ArgumentParser(description="Generate a cops-and-robber HGT instance.")
parser.add_argument("--graph", choices=["star", "cycle", "comb"], default="cycle")
parser.add_argument("--nodes", type=int, default=8, help="number of nodes (default: 8)")
parser.add_argument("--cops", type=int, nargs="+", metavar="NODE", help="starting node of every cop")
parser.add_argument("--robber", type=int, metavar="NODE", help="starting node of the robber")
parser.add_argument("--cop-speed", type=float, default=2.5)
parser.add_argument("--robber-speed", type=float, default=1)
parser.add_argument("--max-steps", type=int, default=15)
parser.add_argument("--time-bound", type=float, default=90)
parser.add_argument("--out", help="output file (default: a file in examples/hgt/cop_robber named after the options)")
args = parser.parse_args()

GRAPH = args.graph
n = args.nodes
if GRAPH == "cycle":
    if n < 3:
        parser.error("a cycle needs at least 3 nodes")
    NODES = circle(n)
    CONNECTIONS = [(i, (i + 1) % n) for i in range(n)]
    COPS_STARTING_NODES = [0]
    ROBBER_STARTING_NODES = n // 2
elif GRAPH == "star":
    if n < 4:
        parser.error("a star needs at least 4 nodes")
    NODES = circle(n - 1) + [(0, 0)]
    CONNECTIONS = [(i, n - 1) for i in range(n - 1)]
    COPS_STARTING_NODES = [0]
    ROBBER_STARTING_NODES = n - 1
else:
    if n < 6 or n % 2 == 1:
        parser.error("a comb needs an even number of at least 6 nodes")
    NODES = [(3 * (i // 2) - 3, 3 * (i % 2)) for i in range(n)]
    CONNECTIONS = sorted([(i, i + 1) for i in range(0, n, 2)] + [(i, i + 2) for i in range(0, n - 2, 2)])
    COPS_STARTING_NODES = [1]
    ROBBER_STARTING_NODES = n - 1

if args.cops is not None:
    COPS_STARTING_NODES = args.cops
if args.robber is not None:
    ROBBER_STARTING_NODES = args.robber
if not all(0 <= node < n for node in COPS_STARTING_NODES + [ROBBER_STARTING_NODES]):
    parser.error(f"starting nodes must be between 0 and {n - 1}")
if args.max_steps < 0 or not math.isfinite(args.time_bound) or args.time_bound < 0:
    parser.error("step and time bounds must be finite and nonnegative")

COP_SPEED = number(args.cop_speed)
ROBBER_SPEED = number(args.robber_speed)
if not all(math.isfinite(speed) and speed > 0 for speed in (COP_SPEED, ROBBER_SPEED)):
    parser.error("speeds must be finite and positive after rounding to three decimal places")

MAX_STEPS = args.max_steps
TIME_BOUND = number(args.time_bound)

# ---------------------------------------------------------------- agents and actions
number_of_cops = len(COPS_STARTING_NODES)
cops = "1cop" if number_of_cops == 1 else f"{number_of_cops}cops"
examples = Path(__file__).resolve().parent.parent / "hgt" / "cop_robber"
file_name = Path(args.out) if args.out else examples / f"{cops}_{GRAPH}_{n}_spd_{COP_SPEED}_cops_robber.json"
agents = [{"name": f"cop_{i}"} for i in range(number_of_cops)] 
agents.append({"name": "robber"})

actions = [{"name": f"v{j}"}  for j in range(len(NODES))]
# ---------------------------------------------------------------- variables
variables = []
for (i, node) in enumerate(NODES):
    variables.append({"name": f"v{i}_x", "expression": f"{node[0]}"})
    variables.append({"name": f"v{i}_y", "expression": f"{node[1]}"})

variables.append({"name": f"cop_speed", "expression": f"{COP_SPEED}"})
variables.append({"name": f"robber_speed", "expression": f"{ROBBER_SPEED}"})

for (i, node) in enumerate(COPS_STARTING_NODES):
    variables.append({"name": f"cop_{i}_x", "expression": f"{NODES[node][0]}"})
    variables.append({"name": f"cop_{i}_y", "expression": f"{NODES[node][1]}"})

    variables.append({"name": f"target_cop_{i}_x", "expression": f"{NODES[node][0]}"})
    variables.append({"name": f"target_cop_{i}_y", "expression": f"{NODES[node][1]}"})

    variables.append({"name": f"cop_{i}_dir_x", "expression": "0"})
    variables.append({"name": f"cop_{i}_dir_y", "expression": "0"})

variables.append({"name": f"robber_x", "expression": f"{NODES[ROBBER_STARTING_NODES][0]}"})
variables.append({"name": f"robber_y", "expression": f"{NODES[ROBBER_STARTING_NODES][1]}"})

variables.append({"name": f"target_robber_x", "expression": f"{NODES[ROBBER_STARTING_NODES][0]}"})
variables.append({"name": f"target_robber_y", "expression": f"{NODES[ROBBER_STARTING_NODES][1]}"})

variables.append({"name": f"robber_dir_x", "expression": "0"})
variables.append({"name": f"robber_dir_y", "expression": "0"})

# ---------------------------------------------------------------- triggers
triggers = [
    {"agent": f"cop_{i}", "trigger": f"target_cop_{i}_x == v{j}_x && target_cop_{i}_y == v{j}_y && cop_{i}_x == v{j}_x && cop_{i}_y == v{j}_y"} for i in range(number_of_cops) for j in range(len(NODES))
] + [{"agent": f"robber", "trigger": f"target_robber_x == v{j}_x && target_robber_y == v{j}_y && robber_x == v{j}_x && robber_y == v{j}_y"} for j in range(len(NODES))]

# ---------------------------------------------------------------- locations
running_flow = (
    [{"expression": f"cop_speed * cop_{i}_dir_x", "variable": f"cop_{i}_x"} for i in range(number_of_cops)] +
    [{"expression": f"cop_speed * cop_{i}_dir_y", "variable": f"cop_{i}_y"} for i in range(number_of_cops)] +
    [{"expression": f"robber_speed * robber_dir_x", "variable": f"robber_x"}, 
     {"expression": f"robber_speed * robber_dir_y", "variable": f"robber_y"}]
)
running_invariant = " && ".join([f"(cop_{i}_x >= {min([node[0] for node in NODES])} && " \
                                 f"cop_{i}_x <= {max([node[0] for node in NODES])} && " \
                                 f"cop_{i}_y >= {min([node[1] for node in NODES])} && " \
                                 f"cop_{i}_y <= {max([node[1] for node in NODES])})"
                                for i in range(number_of_cops)]) + \
                                f" && (robber_x >= {min([node[0] for node in NODES])} && " \
                                f"robber_x <= {max([node[0] for node in NODES])} && " \
                                f"robber_y >= {min([node[1] for node in NODES])} && " \
                                f"robber_y <= {max([node[1] for node in NODES])})" 


locations = [
    {"name": "running", "initial": True,
     "flow": running_flow, "invariant": running_invariant}
]

# ---------------------------------------------------------------- edges

def get_guard(agent:str, node:int) -> str:
    return f"{agent}_x == v{node}_x && {agent}_y == v{node}_y"

def get_jump(agent:str, node:int) -> list:

    return [{"expression": f"(v{node}_x - {agent}_x) / ((v{node}_x - {agent}_x)^2 + (v{node}_y - {agent}_y)^2)^0.5", "variable": f"{agent}_dir_x"}, 
            {"expression": f"(v{node}_y - {agent}_y) / ((v{node}_x - {agent}_x)^2 + (v{node}_y - {agent}_y)^2)^0.5", "variable": f"{agent}_dir_y"},
            {"expression": f"v{node}_x", "variable": f"target_{agent}_x"}, 
            {"expression": f"v{node}_y", "variable": f"target_{agent}_y"}]

edges = []
for (v1, v2) in CONNECTIONS:
    edges.append({
        "guard": get_guard("robber", v1),
        "source": "running", "action": f"v{v2}", "target": "running", "agent": "robber",
        "jump": get_jump("robber", v2),
    })
    for i in range(number_of_cops):
        edges.append({
            "guard": get_guard(f"cop_{i}", v1),
            "source": "running", "action": f"v{v2}", "target": "running", "agent": f"cop_{i}",
            "jump": get_jump(f"cop_{i}", v2),
        })

    edges.append({
        "guard": get_guard("robber", v2),
        "source": "running", "action": f"v{v1}", "target": "running", "agent": "robber",
        "jump": get_jump("robber", v1),
    })
    for i in range(number_of_cops):
        edges.append({
            "guard": get_guard(f"cop_{i}", v2),
            "source": "running", "action": f"v{v1}", "target": "running", "agent": f"cop_{i}",
            "jump": get_jump(f"cop_{i}", v1),
        })

# ---------------------------------------------------------------- queries
cops_names = ", ".join([f"cop_{i}" for i in range(number_of_cops)])
robber_caught = " || ".join([f"(cop_{i}_x == robber_x && cop_{i}_y == robber_y)" for i in range(number_of_cops)])

queries = [
    # Can the cops catch the robber?
    {"formula": f"<<{cops_names}>> F ({robber_caught})"},
    # Dual view: can the robber escape for the whole (bounded) game?
    {"formula": f"<<robber>> G ! ({robber_caught})"},
]

# ---------------------------------------------------------------- termination
termination = {
    "max_steps": str(MAX_STEPS),
    "time_bound": str(TIME_BOUND),
    "state_formula": robber_caught,   # the cops have won
}



game = OrderedDict([
    ("game_type", "HGT"),
    ("description", f"A cop-and-robber pursuit game on a {len(NODES)}-vertex graph. Both run along edges at different speeds. The cops win by reaching the robber's position."),
    ("agents", agents),
    ("actions", actions),
    ("variables", variables),
    ("triggers", triggers),
    ("locations", locations),
    ("edges", edges),
    ("queries", queries),
    ("termination_conditions", termination),
])


with open(file_name, "w") as f:
    json.dump(game, f, indent=4)
    f.write("\n")


print("wrote", file_name)
print("variables:", len(variables), "\n", 
      "agents:", len(agents), "\n",
      "actions:", len(actions), "\n", 
      "triggers:", len(triggers), "\n", 
      "edges:", len(edges), "\n", 
      "locations:", len(locations), "\n", 
      "queries:", len(queries))
