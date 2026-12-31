export deadCellRule

#=
Each leaf, a RawSignal or a ConstantSignal, says whether it applies to dead
cells (`applies_to_dead`). One that does not is not a signal when the cell is
dead. `deadCellRule` returns the rule that is left for a dead cell: the one
made of only the signals that apply.

`_dead` walks the tree from the leaves up and returns each signal with only
the parts that apply to dead cells, or `nothing` if none of it does:

- a raw signal or a constant applies only if it says so;
- a transformer applies if its input does, and is rebuilt around what is left
  of that input;
- an aggregator keeps the inputs that apply, and applies if any are left;
- a mediator applies unless both of its sides are gone.
=#

"""
    deadCellRule(rule::BehaviorRule) -> Union{BehaviorRule,Nothing}

Return the rule that `rule` is for a dead cell: only the signals that apply to
dead cells, or `nothing` if there are none, in which case the rule does not act
on a dead cell. The behavior then keeps its current value, as in PhysiCell.

A [`RawSignal`](@ref) or a [`ConstantSignal`](@ref) applies to dead cells if its
`applies_to_dead` is set, and a transformer applies if its input does. An
aggregator is taken over the inputs that apply, and an aggregator or
mediator with none is itself not a signal of a dead cell. If one side of the
rule's mediator has no signals left, that side is `0`.

A rule from [`bindRule`](@ref) keeps its readers and custom functions.

# Examples
```jldoctest
julia> alive_only = Hill("oxygen", 10, 2); either = Hill(RawSignal("debris", true), 1, 2);

julia> rule = BehaviorRule("migration speed", Mediator(; decreasing=Branch([alive_only, either], 0.0), base_value=1.0));

julia> rawSignalNames(deadCellRule(rule))
1-element Vector{String}:
 "debris"

julia> isnothing(deadCellRule(BehaviorRule("b", Mediator(; increasing=Branch([alive_only])))))
true
```
"""
function deadCellRule(rule::BehaviorRule)
    mediator = _dead(rule.mediator)
    isnothing(mediator) && return nothing
    return BehaviorRule(rule.behavior, ruleType(rule), mediator, rule.behavior_base, rule.behavior_saturation)
end

# The signal as a dead cell sees it, or nothing if it does not apply.
_dead(s::RawSignal) = s.applies_to_dead ? s : nothing #! keeps its reader, if it has one
_dead(s::ConstantSignal) = s.applies_to_dead ? s : nothing

function _dead(s::Union{Reference,PartialHill,Hill,Linear,Heaviside})
    input = _dead(s.input)
    isnothing(input) && return nothing
    return input === s.input ? s : _withInput(s, input)
end

_withInput(s::Reference, input) = Reference(input, s.value, isIncreasing(s))
_withInput(s::PartialHill, input) = PartialHill(input, s.half_max, s.hill_power)
_withInput(s::Hill, input) = Hill(input, s.half_max, s.hill_power)
_withInput(s::Linear, input) = Linear(input, s.signal_min, s.signal_max, isIncreasing(s))
_withInput(s::Heaviside, input) = Heaviside(input, s.threshold, isIncreasing(s))

function _dead(s::Aggregator)
    inputs = AbstractSignal[]
    for input in s.inputs
        kept = _dead(input)
        isnothing(kept) || push!(inputs, kept)
    end
    isempty(inputs) && return nothing
    return Aggregator(aggregatorType(s), inputs, s.custom)
end

function _dead(s::Mediator)
    decreasing = _dead(s.decreasing.aggregator)
    increasing = _dead(s.increasing.aggregator)
    isnothing(decreasing) && isnothing(increasing) && return nothing
    branch(aggregator, old) = Branch(something(aggregator, Aggregator(aggregatorType(old.aggregator), (), old.aggregator.custom)), old.max_response)
    return Mediator(mediatorType(s), branch(decreasing, s.decreasing), branch(increasing, s.increasing), s.base_value, s.custom)
end
