export deadCellRule

#=
A rule is written once but a simulator applies it to live and to dead cells,
and some raw signals mean nothing for a dead cell: each RawSignal says so with
`applies_to_dead`. This file derives, from a rule as written, the rule a dead
cell follows. The simulator keeps the rule as written for live cells and the
result of `deadCellRule` for dead ones.

`_dead` walks the tree from the leaves up and returns each signal as a dead
cell sees it, or `nothing` if it does not apply:

- a raw signal applies only if it says so, and a constant always does;
- a transformer applies if its input does, and is rebuilt around what is left
  of that input;
- an aggregator keeps the inputs that apply. Under `drop` the others are
  removed, and an aggregator with none left does not apply either. Under
  `zero_response` each of the others becomes a constant 0, so nothing is ever
  removed;
- a mediator applies unless both of its sides are gone.
=#

"""
    deadCellRule(rule::BehaviorRule, policy) -> Union{BehaviorRule,Nothing}

Return the rule that a dead cell follows, or `nothing` if it follows none.
`policy` is `:drop` or `:zero_response`, usually the `dead_cells` of the
[`Rules`](@ref) the rule is from.

A [`RawSignal`](@ref) applies to a dead cell if its `applies_to_dead` is set,
a [`ConstantSignal`](@ref) always applies, and a transformer applies if its
input does.

- `:drop`: a signal that does not apply is removed from the aggregator it is
  in, an aggregator or mediator left with no signals is removed in turn, and a
  rule left with no signals gives `nothing`. A dead cell then keeps the value
  the behavior had.
- `:zero_response`: a signal that does not apply is replaced by a constant
  `0`. This is a response of zero, not a raw signal of zero: a decreasing
  `linear` signal would give `1` for a raw signal of zero. Every rule is kept,
  so a rule with no signal that applies sets a dead cell to its base value.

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
    return BehaviorRule(rule.behavior, rule.type, mediator, rule.behavior_base, rule.behavior_saturation)
end

# The signal as a dead cell sees it, or nothing if it does not apply.
_dead(s::RawSignal, ::Bool) = s.applies_to_dead ? s : nothing
_dead(s::ConstantSignal, ::Bool) = s

function _dead(s::Union{Reference,PartialHill,Hill,Linear,Heaviside}, zero_response::Bool)
    input = _dead(s.input, zero_response)
    isnothing(input) && return nothing
    return input === s.input ? s : _withInput(s, input)
end

_withInput(s::Reference, input) = Reference(input, s.value, s.increasing)
_withInput(s::PartialHill, input) = PartialHill(input, s.half_max, s.hill_power)
_withInput(s::Hill, input) = Hill(input, s.half_max, s.hill_power)
_withInput(s::Linear, input) = Linear(input, s.signal_min, s.signal_max, s.increasing)
_withInput(s::Heaviside, input) = Heaviside(input, s.threshold, s.increasing)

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
    return Aggregator(s.kind, inputs)
end

function _dead(s::Mediator, zero_response::Bool)
    decreasing = _dead(s.decreasing.aggregator, zero_response)
    increasing = _dead(s.increasing.aggregator, zero_response)
    isnothing(decreasing) && isnothing(increasing) && return nothing
    branch(aggregator, old) = Branch(something(aggregator, Aggregator(old.aggregator.kind, AbstractSignal[])), old.max_response)
    return Mediator(s.kind, branch(decreasing, s.decreasing), branch(increasing, s.increasing), s.base_value)
end
