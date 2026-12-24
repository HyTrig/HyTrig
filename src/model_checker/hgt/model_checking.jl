"""
    model_checking.jl

Model checking of Hybrid ATL queries for Hybrid Games with Triggers. The game tree is explored
depth first. At every configuration that is reached by an action (a decision node), time
passes until a trigger is satisfied for the first time. Then its agent may act.

A play ends at a termination condition or in a deadlock. A configuration is deadlocked if time
cannot pass, i.e. the invariant fails right after it, and no trigger that is satisfied there for
the first time has an enabled action (Definition III.4 of the paper). A deadlock is decided by the
values of the invariant and not by the time to its bound, so it does not depend on the speed of
the flow. A configuration in which a play ends can also be deadlocked.

# Types:
- `Search`: The game and everything that stays the same during the evaluation of a query.

# Functions:
- `check_query(game, termination_conditions, query)::Tuple{Bool, RootNode, Float64}`: Check a query.

# Authors:
-
"""

export check_query

"""
    Search

One evaluation of a query. `decisions` lists all triggers with their agents. The triggers of the
opponents come first, so that they have priority if several triggers are satisfied at once.

# Fields
- `coalition`: The agents that try to satisfy `objective`.
- `reach`: Whether the objective must hold eventually, and otherwise always.
- `waits`: Whether the objective depends on deadlocks.
- `pause`: Called regularly. It may throw to cancel the search.
"""
struct Search
    game::HGT_Game
    conditions::Termination_Conditions
    coalition::Vector{Agent}
    objective::State_Formula
    reach::Bool
    waits::Bool
    index::Dict{Variable, Int}
    locations::Dict{Symbol, Compiled_Location}
    decisions::Vector{Pair{Agent, Constraint}}
    triggers::Vector{ConstraintFn}
    edges::Dict{Tuple{Symbol, Decision}, Vector{HGT_Edge}}
    pause::Function
end

function Search(game::HGT_Game, conditions::Termination_Conditions, coalition::Vector{Agent},
                objective::State_Formula, reach::Bool, pause)
    index = variable_indices(game.initial_valuation)
    opponents = setdiff(game.agents, coalition)
    decisions = Pair{Agent, Constraint}[agent => trigger for agent in Iterators.flatten((opponents, coalition))
                                        for trigger in unique(get(game.triggers, agent, Constraint[]))]
    constraints = Constraint[get_all_constraints(Logic_Formula[objective, conditions.state_formula])...; last.(decisions)]
    atoms = unique(reduce(vcat, get_atomic_constraints.(constraints); init=Constraint[]))
    locations = Dict(loc.name => compile_location(loc, atoms, index) for loc in game.locations)
    triggers = ConstraintFn[ConstraintFn(compile_constraint(trigger, index)) for (_, trigger) in decisions]
    edges = Dict{Tuple{Symbol, Decision}, Vector{HGT_Edge}}()
    for edge in game.edges
        push!(get!(Vector{HGT_Edge}, edges, (edge.start_location.name, edge.decision)), edge)
    end
    return Search(game, conditions, coalition, objective, reach, mentions_deadlock(objective), index, locations,
                  decisions, triggers, edges, pause)
end

"Whether a play ends in `config` after `level` actions."
function _is_terminal(search::Search, config::Configuration, level::Int64)::Bool
    return config.global_clock >= search.conditions.time_limit ||
        level >= search.conditions.max_steps ||
        evaluate_state(search.conditions.state_formula, config, false)
end

const MIN_SEPARATION = 0.00001
const ActionResult = Union{DecisionNode, Evolution_Error}

# A violated model assumption is fatal, even when another action could win.
struct AmbiguousDecision <: Exception
    message::String
end

function _branch_failure(e)
    e isa Evolution_Error && return e
    e isa Union{DomainError, DivideError, OverflowError} && return Evolution_Error(sprint(showerror, e))
    rethrow()
end

function _action_children(search::Search, parent::TriggerNode)::Vector{ActionResult}
    agent = parent.reaching_trigger.first
    children = ActionResult[]
    now = parent.config.global_clock
    history = parent.parent.last_taken
    for action in search.game.actions
        decision = agent => action
        last = get(history, decision, -Inf)
        (now == last || now < last + MIN_SEPARATION) && continue
        successor = nothing
        failure = nothing
        for edge in get(search.edges, (parent.config.location.name, decision), ())
            candidate = try
                _successor(parent.config, edge)
            catch e
                reason = _branch_failure(e)
                failure = Evolution_Error("edge $(edge.name) ($agent/$action): $(reason.message)")
                continue
            end
            isnothing(candidate) && continue
            isnothing(successor) || throw(AmbiguousDecision(
                "multiple enabled edges for $agent/$action in $(parent.config.location.name) at time $now"))
            successor = candidate
        end
        if !isnothing(failure)
            push!(children, failure)
        elseif !isnothing(successor)
            taken = copy(history)
            taken[decision] = now
            push!(children, DecisionNode(parent, decision, successor, parent.level + 1, taken, []))
        end
    end
    return children
end

# --------------------------------------------------------------------------- #
# Timed evolution of a node
# --------------------------------------------------------------------------- #

"""
    Residence

The time that a play spends in the location of `node`, up to the current instant.

# Fields
- `run`: The evolution of the variables.
- `satisfied[i]`: Whether the `i`-th trigger has been satisfied before.
- `active`: The number of the last instant at which a trigger with an enabled action was satisfied for the first time.
- `instant`: The number of the current instant.
"""
mutable struct Residence
    const node::Union{RootNode, DecisionNode}
    const location::Compiled_Location
    const run::Flow_Run
    const satisfied::BitVector
    active::Int
    instant::Int
end

function Residence(search::Search, node::Union{RootNode, DecisionNode}, horizon::Float64)
    location = search.locations[node.config.location.name]
    run = Flow_Run(location, valuation_to_vector(node.config.valuation), horizon)
    return Residence(node, location, run, falses(length(search.triggers)), 0, 1)
end

function _configuration(search::Search, node, instant::Instant)::Configuration
    limit = search.conditions.time_limit
    clock = node.config.global_clock + instant.time
    # The end of the evolution is the time limit, also after rounding
    return Configuration(node.config.location, valuation_from_vector(node.config.valuation, instant.values),
                         instant.time >= limit - node.config.global_clock ? max(clock, limit) : clock)
end

"The triggers that are satisfied for the first time in `config`, with their enabled actions."
function _trigger_nodes!(search::Search, residence::Residence, config::Configuration, values::Vector{Float64})
    nodes = Pair{TriggerNode, Vector{ActionResult}}[]
    for (i, trigger) in enumerate(search.triggers)
        residence.satisfied[i] && continue
        triggered = try
            trigger(values)
        catch e
            _branch_failure(e)
        end
        triggered === false && continue
        residence.satisfied[i] = true
        node = TriggerNode(residence.node, search.decisions[i], config, residence.node.level, [])
        actions = triggered isa Evolution_Error ? ActionResult[triggered] : _action_children(search, node)
        isempty(actions) && continue
        residence.active = residence.instant
        push!(nodes, node => actions)
    end
    return nodes
end

"The comparisons of the invariant that change between two instants."
_changed_bounds(location::Compiled_Location, before::Vector{Float64}, after::Vector{Float64}) =
    Int[k for (k, atom) in enumerate(location.bound_atoms) if atom(before) != atom(after)]

"""
    _blocked_since(residence::Residence, failed::Vector{Int})::Int

The number of the first instant that cannot be distinguished from the current one, at which the
comparisons `failed` of the invariant stop time. They have been within the tolerance of their
bounds since then.
"""
_blocked_since(residence::Residence, failed::Vector{Int})::Int =
    min(residence.instant, maximum(k -> residence.run.since[k], failed; init=1))

"Time after which a flow that has not left the tolerance of a bound is considered to stay there."
const PATIENCE = 1e6

"""
    _blocked_at_end(search::Search, residence::Residence, values::Vector{Float64})::Union{Int, Nothing}

As `_blocked_since` for the instant with the given values, at which the play ends, or `nothing` if
time could pass. The evolution continues beyond the end of the play until this is clear.
"""
function _blocked_at_end(search::Search, residence::Residence, values::Vector{Float64})::Union{Int, Nothing}
    location = residence.location
    # Time can pass if the bounds are not close
    near(k) = abs(location.conditions[k].value(values)) <= TOLERANCE * (1 + NEGLIGIBLE)
    any(near, 1:location.bounds) || return nothing
    beyond = Flow_Run(location, values, PATIENCE)
    before = values
    while any(==(1), beyond.since)
        search.pause()
        next = try
            next_instant!(beyond, search.pause)
        catch e
            # What happens after the end of the play cannot make the answer unreliable
            e isa Evolution_Error || rethrow()
            nothing
        end
        isnothing(next) && return nothing
        if !location.invariant(next.values)
            failed = _changed_bounds(location, before, next.values)
            # If a bound left the tolerance in between, then time could pass before it was reached
            return all(k -> beyond.since[k] == 1, failed) ? _blocked_since(residence, failed) : nothing
        end
        before = next.values
    end
    return nothing
end

# --------------------------------------------------------------------------- #
# Game tree
# --------------------------------------------------------------------------- #

"End the play in `config` and return whether it satisfies the objective."
function _finish!(search::Search, node, config::Configuration, deadlock::Bool)::Bool
    result = evaluate_state(search.objective, config, deadlock)
    result && push!(node.children, FinalNode(node, config, node.level, deadlock))
    return result
end

"""
    _decided!(search::Search, node, config::Configuration)::Bool

Whether `config`, which is not deadlocked, reaches the objective or violates it.
"""
function _decided!(search::Search, node, config::Configuration)::Bool
    evaluate_state(search.objective, config, false) == search.reach || return false
    search.reach && push!(node.children, PropertyNode(node, config, node.level))
    return true
end

"""
    _explore!(search::Search, node::Union{RootNode, DecisionNode})::Bool

Whether the coalition can enforce the objective from `node`. The strategy is added to the tree.
"""
function _explore!(search::Search, node::Union{RootNode, DecisionNode})::Bool
    search.pause()
    config = node.config
    # No evolution is needed if the first configuration decides
    !search.waits && _decided!(search, node, config) && return search.reach
    ends = _is_terminal(search, config, node.level)
    # Initializing Tsit5 can itself evaluate an undefined derivative. A
    # decision at entry may still settle the query without advancing time.
    initial_failure = nothing
    residence = try
        Residence(search, node, ends ? 0.0 : search.conditions.time_limit - config.global_clock)
    catch e
        initial_failure = _branch_failure(e)
        Residence(search, node, 0.0)
    end
    values = valuation_to_vector(config.valuation)
    # Only the initial configuration can violate its invariant. Neither time nor an action is possible then.
    residence.location.invariant(values) || return _finish!(search, node, config, true)

    # An unknown coalition choice can only invalidate a loss. An unknown
    # opponent choice can only invalidate a win. Earlier choices retain priority.
    unknown_own = unknown_opponent = nothing
    function resolve(answer)
        failure = answer ? unknown_opponent : unknown_own
        isnothing(failure) || throw(failure)
        return answer
    end
    last_outcome = nothing
    while true
        # The next instant shows whether time can pass at this one
        next, failure, blocked = nothing, nothing, nothing
        if ends
            blocked = search.waits ? _blocked_at_end(search, residence, values) : nothing
        elseif !isnothing(initial_failure)
            failure = initial_failure
        else
            try
                next = next_instant!(residence.run, search.pause)
            catch e
                failure = _branch_failure(e)
            end
            if !isnothing(next) && !residence.location.invariant(next.values)
                blocked = _blocked_since(residence, _changed_bounds(residence.location, values, next.values))
            end
        end

        children = nothing
        if !isnothing(blocked)
            children = _trigger_nodes!(search, residence, config, values)
            residence.active < blocked && return resolve(_finish!(search, node, config, true))
        end
        _decided!(search, node, config) && return resolve(search.reach)
        ends && return resolve(_finish!(search, node, config, false))
        isnothing(children) && (children = _trigger_nodes!(search, residence, config, values))
        for (child, actions) in children
            own = child.reaching_trigger.first in search.coalition
            for action in actions
                outcome = try
                    action isa Evolution_Error ? action : _explore!(search, action)
                catch e
                    _branch_failure(e)
                end
                last_outcome = outcome
                if outcome isa Evolution_Error
                    if own
                        unknown_own = outcome
                    else
                        unknown_opponent = outcome
                    end
                    continue
                end
                # One good action of the coalition suffices, but all actions of the opponents have to be good
                if own && outcome
                    push!(child.children, action)
                    push!(node.children, child)
                    return resolve(true)
                elseif !own && !outcome
                    return resolve(false)
                end
                own || push!(child.children, action)
            end
            isempty(child.children) || push!(node.children, child)
        end
        # The play has to continue with the last action if time is blocked
        if !isnothing(blocked)
            last_outcome isa Evolution_Error && throw(last_outcome)
            return resolve(last_outcome::Bool)
        end
        # The answer depends on the unknown rest of the evolution
        isnothing(failure) || throw(failure)

        residence.instant += 1
        values = next.values
        config = _configuration(search, node, next)
        ends = _is_terminal(search, config, node.level)
    end
end

"Whether the configuration of `node` is deadlocked."
function _is_deadlocked(search::Search, node::RootNode)::Bool
    residence = Residence(search, node, 0.0)
    values = valuation_to_vector(node.config.valuation)
    residence.location.invariant(values) || return true
    isnothing(_blocked_at_end(search, residence, values)) && return false
    groups = _trigger_nodes!(search, residence, node.config, values)
    isempty(groups) && return true
    any(a isa DecisionNode for (_, group) in groups for a in group) && return false
    throw(first(groups).second[1])
end

"""
    check_query(game::HGT_Game, termination_conditions, query; pause=() -> nothing)

Check a query. Returns the answer, the game tree and the evaluation time in seconds. The tree
contains the strategy of the coalition of `<<A>>` if the answer is true, and the strategy of the
other agents against `[[A]]` if it is false. Throws an `Evolution_Error` if the answer depends on
an unreliable flow or undefined arithmetic, or a decision has multiple enabled edges.
`pause` is called regularly and may throw to cancel.
"""
function check_query(game::HGT_Game, termination_conditions::Termination_Conditions, query::Strategy_Formula;
                     pause=() -> nothing)::Tuple{Bool, RootNode, Float64}
    try
        return _check_hgt(game, termination_conditions, query, pause)
    catch e
        e isa AmbiguousDecision && throw(Evolution_Error(e.message))
        throw(_branch_failure(e))
    end
end

function _check_hgt(game, termination_conditions, query, pause)
    start = time()
    root = RootNode(initial_configuration(game), 0, Dict{Decision, Float64}(), [])
    others(agents) = setdiff(game.agents, agents)
    explore(agents, f, reach) = _explore!(Search(game, termination_conditions, agents, f, reach, pause), root)
    result = @match query begin
        Strategy_to_State(f) => evaluate_state(f, root.config, mentions_deadlock(f) &&
            _is_deadlocked(Search(game, termination_conditions, game.agents, f, true, pause), root))
        Exist_Eventually(agents, f) => explore(agents, f, true)
        Exist_Always(agents, f) => explore(agents, f, false)
        # The other agents have no strategy against the property
        All_Eventually(agents, f) => !explore(others(agents), State_Not(f), false)
        All_Always(agents, f) => !explore(others(agents), State_Not(f), true)
    end
    return result, root, round4(time() - start)
end
