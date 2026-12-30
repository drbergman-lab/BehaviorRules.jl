export bindRule, rawSignalNames

struct _Binder{A,F,G}
    accessor::A
    custom_aggregator::F
    custom_mediator::G
end

# The same signal with the simulator's readers and custom functions in place.
function _bind(b::_Binder, s::RawSignal)
    reader = b.accessor(s.name)
    isnothing(reader) && throw(MissingSignalError(s.name))
    return RawSignal(s.name, s.applies_to_dead, reader)
end
_bind(::_Binder, s::ConstantSignal) = s
_bind(b::_Binder, s::Reference) = Reference(_bind(b, s.input), s.value, isIncreasing(s))
_bind(b::_Binder, s::PartialHill) = PartialHill(_bind(b, s.input), s.half_max, s.hill_power)
_bind(b::_Binder, s::Hill) = Hill(_bind(b, s.input), s.half_max, s.hill_power)
_bind(b::_Binder, s::Linear) = Linear(_bind(b, s.input), s.signal_min, s.signal_max, isIncreasing(s))
_bind(b::_Binder, s::Heaviside) = Heaviside(_bind(b, s.input), s.threshold, isIncreasing(s))
function _bind(b::_Binder, s::Aggregator)
    custom = aggregatorType(s) === :custom ? something(b.custom_aggregator, Some(s.custom)) : nothing
    aggregatorType(s) === :custom && isnothing(custom) &&
        throw(UnsupportedRuleError("custom aggregator: pass its function to bindRule as `custom_aggregator`"))
    inputs = AbstractSignal[]
    for input in s.inputs
        push!(inputs, _bind(b, input))
    end
    return Aggregator(aggregatorType(s), inputs, custom)
end
_bind(b::_Binder, m::Mediator) = _bind(b, m, true)
function _bind(b::_Binder, m::Mediator, is_input::Bool)
    is_input && isnothing(m.base_value) &&
        throw(ArgumentError("A mediator used as an input has no behavior to take a base value from, so it must have a base_value."))
    custom = mediatorType(m) === :custom ? something(b.custom_mediator, Some(m.custom)) : nothing
    mediatorType(m) === :custom && isnothing(custom) &&
        throw(UnsupportedRuleError("custom mediator: pass its function to bindRule as `custom_mediator`"))
    branch(old::Branch) = Branch(_bind(b, old.aggregator), old.max_response)
    return Mediator(mediatorType(m), branch(m.decreasing), branch(m.increasing), m.base_value, custom)
end

"""
    bindRule(rule::BehaviorRule, accessor; custom_aggregator=nothing, custom_mediator=nothing) -> BehaviorRule

Return `rule` with a simulator's reader in each [`RawSignal`](@ref), ready to
be evaluated for every agent at every step.

`accessor(name)` is called once for each raw signal of the rule and returns
the function that reads that signal: `read(context)` gives its value, any
`Real`, where `context` is whatever [`evaluateRule`](@ref) is later given,
such as a cell. Only `accessor` is called here, never the functions it
returns, so a rule can be bound before there is anything to read. If
`accessor(name)` returns `nothing`, a [`MissingSignalError`](@ref) is thrown.

Nothing else about the rule changes. Evaluating the result involves no
dispatch at run time and allocates nothing, provided the readers do not.

A `custom` aggregator or mediator is computed by the functions given here:
`custom_aggregator(xs)` for the tuple `xs` of the values of its inputs, and
`custom_mediator(D, U, b_min, b_base, b_max)` as in [`mediateResponse`](@ref).
Without them such a rule throws an [`UnsupportedRuleError`](@ref). An
aggregator with no inputs is `0`, and its function is not called.

`bindRule(nothing, accessor)` is `nothing`, so that the result of
[`deadCellRule`](@ref) can be bound directly.

# Examples
```jldoctest
julia> rule = BehaviorRule("cycle entry", Mediator(; increasing=Branch([PartialHill("oxygen", 10, 2)], 3.0)));

julia> bound = bindRule(rule, name -> (cell -> cell[Symbol(name)]));

julia> evaluateRule(bound, (oxygen=10.0, pressure=0.2); base=1.0)
2.0
```
"""
function bindRule(rule::BehaviorRule, accessor; custom_aggregator=nothing, custom_mediator=nothing)
    mediator = _bind(_Binder(accessor, custom_aggregator, custom_mediator), rule.mediator, false)
    return BehaviorRule(rule.behavior, ruleType(rule), mediator, rule.behavior_base, rule.behavior_saturation)
end
bindRule(::Nothing, accessor; kwargs...) = nothing

"""
    rawSignalNames(x) -> Vector{String}

Return the names of the raw signals that a signal, a [`BehaviorRule`](@ref), a
[`BehaviorRuleset`](@ref), or [`Rules`](@ref) reads, each once, in order of
first appearance.
"""
rawSignalNames(x) = _rawSignalNames!(String[], x)

_rawSignalNames!(names, s::RawSignal) = (s.name in names || push!(names, s.name); names)
function _rawSignalNames!(names, s::AbstractSignal)
    for input in _inputs(s)
        _rawSignalNames!(names, input)
    end
    return names
end
_rawSignalNames!(names, rule::BehaviorRule) = _rawSignalNames!(names, rule.mediator)
_rawSignalNames!(names, ruleset::BehaviorRuleset) = (foreach(rule -> _rawSignalNames!(names, rule), ruleset.rules); names)
_rawSignalNames!(names, rules::Rules) = (foreach(ruleset -> _rawSignalNames!(names, ruleset), rules.rulesets); names)
