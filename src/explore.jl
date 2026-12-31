export evaluateBehavior

#=
Trying out a rule away from a simulation: its value at chosen signal values,
with placeholders for what the simulator would supply, and the range over which
each signal is worth plotting. dose_response.jl, the Plots recipe, and the
default ranges of the HTML explorer follow these.
=#

# Placeholders for a rule that leaves these to the simulator, so that it can still be explored.
const _DEFAULT_B_MIN  = 0.1
const _DEFAULT_B_BASE = 1.0
const _DEFAULT_B_MAX  = 10.0

"""
    evaluateBehavior(rule::BehaviorRule, signals::AbstractDict{<:AbstractString,<:Real};
                     b_min=nothing, b_base=nothing, b_max=nothing) -> Float64

Evaluate `rule` at the given raw signal values. For a setter the result is the
value of the behavior, and for an accumulator or attenuator it is the rate of
change of the behavior.

`signals` must have a value for every raw signal of the rule; otherwise a
[`MissingSignalError`](@ref) is thrown. `b_min`, `b_base`, and `b_max` replace the
decreasing max response, the base value, and the increasing max response of
the rule, to explore what it would do with others. Where the rule has none
and none is given, the placeholders `0.1`, `1.0`, and `10.0` are used; in a
simulation these come from the cell type instead, as in
[`evaluateRule`](@ref).

# Examples
```jldoctest
julia> rule = BehaviorRule("cycle entry", Mediator(; increasing=Branch([PartialHill("oxygen", 10, 2)], 3.0)));

julia> evaluateBehavior(rule, Dict("oxygen" => 10.0))
2.0

julia> evaluateBehavior(rule, Dict("oxygen" => 10.0); b_base=0)
1.5
```
"""
function evaluateBehavior(rule::BehaviorRule, signals::AbstractDict{<:AbstractString,<:Real};
                          b_min::Union{Nothing,Real}=nothing, b_base::Union{Nothing,Real}=nothing, b_max::Union{Nothing,Real}=nothing)
    mediator = rule.mediator
    D = evaluateSignal(mediator.decreasing.aggregator, signals)
    U = evaluateSignal(mediator.increasing.aggregator, signals)
    bm = something(b_min, mediator.decreasing.max_response, _DEFAULT_B_MIN)
    b0 = something(b_base, mediator.base_value, _DEFAULT_B_BASE)
    bM = something(b_max, mediator.increasing.max_response, _DEFAULT_B_MAX)
    isnothing(mediator.custom) || return float(mediator.custom(D, U, bm, b0, bM))
    return float(mediateResponse(Val(mediatorType(mediator)), D, U, bm, b0, bM))
end

#=
A range to vary the raw signal of an elementary signal over when plotting:
from where the transformer is off to well past where it is on.
=#
function suggestSignalRange(e::_Elementary)
    s = e.signal
    if s isa Linear
        width = s.signal_max - s.signal_min
        return (s.signal_min - 0.2width, s.signal_max + 0.2width)
    elseif s isa Heaviside
        return (s.threshold - 1, s.threshold + 1)
    end
    reference = e.reference
    if s isa Union{PartialHill,Hill}
        isnothing(reference) && return (0.0, 3.0 * s.half_max)
        distance = s.half_max_distance
        return isIncreasing(reference) ? (reference.value, reference.value + 3 * distance) : (reference.value - 3 * distance, reference.value)
    end
    base = isnothing(reference) ? 0.0 : reference.value
    return (base, base + 1.0)
end
