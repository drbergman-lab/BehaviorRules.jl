export evaluateSignal, evaluateRule, rawSignalNames, MissingSignalError

#=
Evaluate a tree from the formulas. This is the reference meaning of a rule, for
checks, plots, and tests. A simulator that evaluates a rule for every agent at
every step builds its own representation from the tree instead.
=#

"""
    MissingSignalError(name::String)

Thrown by [`evaluateSignal`](@ref) and [`evaluateRule`](@ref) when the values
they are given do not include the raw signal `name`.
"""
struct MissingSignalError <: Exception
    name::String
end
Base.showerror(io::IO, e::MissingSignalError) = print(io, "MissingSignalError: no value supplied for signal '", e.name, "'")

_rawValue(values::AbstractDict, name::String) = haskey(values, name) ? float(values[name]) : throw(MissingSignalError(name))
_rawValue(values, name::String) = float(values(name))

"""
    evaluateSignal(signal::AbstractSignal, values) -> Float64

Return the value of `signal`. `values` gives the raw signals: a dictionary
from name to number, or a function of the name. A name missing from a
dictionary throws a [`MissingSignalError`](@ref).

A `custom` aggregator or mediator throws an [`UnsupportedRuleError`](@ref),
and a [`Mediator`](@ref) without a `base_value` throws an `ArgumentError`;
use [`evaluateRule`](@ref) for the mediator of a rule.

# Examples
```jldoctest
julia> evaluateSignal(Hill("oxygen", 10, 2), Dict("oxygen" => 10.0))
0.5

julia> evaluateSignal(Aggregator(["a", Linear("b", 0, 4)]; kind=:sum), name -> 2.0)
2.5
```
"""
evaluateSignal(s::RawSignal, values) = _rawValue(values, s.name)
evaluateSignal(s::ConstantSignal, values) = s.value
evaluateSignal(s::Reference, values) = referenceDifference(evaluateSignal(s.input, values), s.value; increasing=s.increasing)
evaluateSignal(s::PartialHill, values) = partialHillResponse(evaluateSignal(s.input, values), s.half_max, s.hill_power)
evaluateSignal(s::Hill, values) = hillResponse(evaluateSignal(s.input, values), s.half_max, s.hill_power)
evaluateSignal(s::Linear, values) = _linear(s, evaluateSignal(s.input, values))

# The direction is a field, so pick between the two methods that hold the formulas.
_linear(s::Linear, x::Real) = s.increasing ? linearResponse(Val(:increasing), x, s.signal_min, s.signal_max, s.inverse_range) :
                                             linearResponse(Val(:decreasing), x, s.signal_min, s.signal_max, s.inverse_range)
evaluateSignal(s::Heaviside, values) = heavisideResponse(evaluateSignal(s.input, values), s.threshold; increasing=s.increasing)
evaluateSignal(s::Aggregator, values) = float(aggregateResponse(Val(s.kind), Float64[evaluateSignal(input, values) for input in s.inputs]))
evaluateSignal(s::Mediator, values) = _mediate(s, values, s.base_value)

function _mediate(m::Mediator, values, base::Union{Nothing,Real})
    isnothing(base) && throw(ArgumentError("The mediator has no base value. Give it a base_value or, for the mediator of a rule, pass `base` to evaluateRule."))
    D = evaluateSignal(m.decreasing.aggregator, values)
    U = evaluateSignal(m.increasing.aggregator, values)
    b_min = something(m.decreasing.max_response, base)
    b_max = something(m.increasing.max_response, base)
    return float(mediateResponse(Val(m.kind), D, U, b_min, base, b_max))
end

"""
    evaluateRule(rule::BehaviorRule, values; base=nothing) -> Float64

Return the value of the mediator of `rule`, with `values` as in
[`evaluateSignal`](@ref). For a `:setter` this is the value of the behavior;
for an `:accumulator` or `:attenuator` it is the rate at which the behavior
moves.

`base` is the behavior's value for the cell type. A setter whose mediator has
no `base_value` uses it, and throws an `ArgumentError` without it. A max
response that was omitted is the base value.

# Examples
```jldoctest
julia> rule = BehaviorRule("cycle entry", Mediator(; increasing=Branch([PartialHill("oxygen", 10, 2)], 3.0)));

julia> evaluateRule(rule, Dict("oxygen" => 10.0); base=1.0)
2.0
```
"""
function evaluateRule(rule::BehaviorRule, values; base::Union{Nothing,Real}=nothing)
    b_base = rule.mediator.base_value
    if isnothing(b_base)
        b_base = rule.type === :setter ? base : 0.0
    end
    return _mediate(rule.mediator, values, b_base)
end

"""
    rawSignalNames(x) -> Vector{String}

Return the names of the raw signals that a signal, a [`BehaviorRule`](@ref), a
[`BehaviorRuleset`](@ref), or [`Rules`](@ref) reads, each once, in order of
first appearance.
"""
rawSignalNames(x) = _rawSignalNames!(String[], x)

_rawSignalNames!(names, s::RawSignal) = (s.name in names || push!(names, s.name); names)
_rawSignalNames!(names, s::AbstractSignal) = (foreach(input -> _rawSignalNames!(names, input), _inputs(s)); names)
_rawSignalNames!(names, rule::BehaviorRule) = _rawSignalNames!(names, rule.mediator)
_rawSignalNames!(names, ruleset::BehaviorRuleset) = (foreach(rule -> _rawSignalNames!(names, rule), ruleset.rules); names)
_rawSignalNames!(names, rules::Rules) = (foreach(ruleset -> _rawSignalNames!(names, ruleset), rules.rulesets); names)
