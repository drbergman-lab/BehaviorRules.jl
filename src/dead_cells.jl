export deadCellRule

#=
Each RawSignal says whether it applies to dead cells (`applies_to_dead`). That
is all the rules themselves say about dead cells. What a simulator does with a
dead cell is its own decision: it may skip dead cells, run the same rule, or
run a different one.

`deadCellRule` is a tool for the last of these. Given a rule, it returns the
rule made of only the signals that apply to dead cells, so a simulator that
wants one does not have to walk the tree itself. Nothing else in the package
calls it.

`_dead` walks the tree from the leaves up and returns each signal with only
the parts that apply to dead cells, or `nothing` if none of it does:

- a raw signal applies only if it says so, and a constant always does;
- a transformer applies if its input does, and is rebuilt around what is left
  of that input;
- an aggregator keeps the inputs that apply. With `:drop` the others are
  removed, and an aggregator with none left does not apply either. With
  `:zero_response` each of the others becomes a constant 0, so nothing is
  ever removed;
- a mediator applies unless both of its sides are gone.
=#

"""
    deadCellRule(rule::BehaviorRule, policy) -> Union{BehaviorRule,Nothing}

Return `rule` restricted to the signals that apply to dead cells, or `nothing`
if no rule is left. This is a helper for a simulator that evaluates a separate
rule for dead cells; whether and how dead cells follow rules is the
simulator's decision.

A [`RawSignal`](@ref) applies to dead cells if its `applies_to_dead` is set,
a [`ConstantSignal`](@ref) always applies, and a transformer applies if its
input does. `policy` says what becomes of a signal that does not apply:

- `:drop`: it is removed from the aggregator it is in, an aggregator or
  mediator left with no signals is removed in turn, and a rule left with no
  signals gives `nothing`.
- `:zero_response`: it is replaced by a constant `0`. This is a response of
  zero, not a raw signal of zero: a decreasing `linear` signal would give `1`
  for a raw signal of zero. Every rule is kept, so a rule with no signal that
  applies evaluates to its base value. This is what PhysiCell does.

A rules file can name one of the two in its `dead_cells` attribute, which is
the `dead_cells` field of [`Rules`](@ref).

# Examples
```jldoctest
julia> alive_only = Hill("oxygen", 10, 2); either = Hill(RawSignal("debris", true), 1, 2);

julia> rule = BehaviorRule("migration speed", Mediator(; decreasing=Branch([alive_only, either], 0.0), base_value=1.0));

julia> length(deadCellRule(rule, :drop).mediator.decreasing.aggregator.inputs)
1

julia> deadCellRule(rule, :zero_response).mediator.decreasing.aggregator.inputs[1]
ConstantSignal(0.0)

julia> isnothing(deadCellRule(BehaviorRule("b", Mediator(; increasing=Branch([alive_only]))), :drop))
true
```
"""
function deadCellRule(rule::BehaviorRule, policy::Union{Symbol,AbstractString})
    zero_response = _kind(canonicalDeadCellPolicy, deadCellPolicies(), policy, "dead-cell policy") === :zero_response
    mediator = _dead(rule.mediator, zero_response)
    isnothing(mediator) && return nothing
    return BehaviorRule(rule.behavior, ruleType(rule), mediator, rule.behavior_base, rule.behavior_saturation)
end

# The signal as a dead cell sees it, or nothing if it does not apply.
_dead(s::RawSignal, ::Bool) = s.applies_to_dead ? s : nothing #! keeps its reader, if it has one
_dead(s::ConstantSignal, ::Bool) = s

function _dead(s::Union{Reference,PartialHill,Hill,Linear,Heaviside}, zero_response::Bool)
    input = _dead(s.input, zero_response)
    isnothing(input) && return nothing
    return input === s.input ? s : _withInput(s, input)
end

_withInput(s::Reference, input) = Reference(input, s.value, isIncreasing(s))
_withInput(s::PartialHill, input) = PartialHill(input, s.half_max, s.hill_power)
_withInput(s::Hill, input) = Hill(input, s.half_max, s.hill_power)
_withInput(s::Linear, input) = Linear(input, s.signal_min, s.signal_max, isIncreasing(s))
_withInput(s::Heaviside, input) = Heaviside(input, s.threshold, isIncreasing(s))

function _dead(s::Aggregator, zero_response::Bool)
    inputs = AbstractSignal[]
    for input in s.inputs
        kept = _dead(input, zero_response)
        if !isnothing(kept)
            push!(inputs, kept)
        elseif zero_response
            push!(inputs, ConstantSignal(0.0))
        end
    end
    isempty(inputs) && !zero_response && return nothing
    return Aggregator(aggregatorType(s), inputs, s.custom)
end

function _dead(s::Mediator, zero_response::Bool)
    decreasing = _dead(s.decreasing.aggregator, zero_response)
    increasing = _dead(s.increasing.aggregator, zero_response)
    isnothing(decreasing) && isnothing(increasing) && return nothing
    branch(aggregator, old) = Branch(something(aggregator, Aggregator(aggregatorType(old.aggregator), (), old.aggregator.custom)), old.max_response)
    return Mediator(mediatorType(s), branch(decreasing, s.decreasing), branch(increasing, s.increasing), s.base_value, s.custom)
end
