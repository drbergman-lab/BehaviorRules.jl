export evaluateSignal, evaluateRule, advanceRule, evaluateBehavior

#=
Evaluate a rule from the formulas. There is one evaluator. The direction of
each signal, the kind of each aggregator and mediator, and the type of every
input are type parameters (see signals.jl), so Julia compiles one method for a
whole rule with the formulas already chosen: no dispatch at run time and no
allocation.

The only thing a file cannot say is how to read a raw signal. A rule as read
has no readers, and its raw signals are looked up by name in what it is given
(a dictionary, or a function of the name), which suits checks, plots, and
tests. A simulator calls `bindRule` (bind.jl) once to put its own reader in
each raw signal, and then evaluates the rule for every agent at every step.
=#

_rawValue(values::AbstractDict, name::String) = haskey(values, name) ? Float64(values[name]) : throw(MissingSignalError(name))
_rawValue(values, name::String) = Float64(values(name))

@inline _value(s::RawSignal{Nothing}, context) = _rawValue(context, s.name)
@inline _value(s::RawSignal, context) = Float64(s.reader(context))
@inline _value(s::ConstantSignal, context) = s.value
@inline _value(s::Reference{D}, context) where {D} = referenceDifference(Val(D), _value(s.input, context), s.value)
@inline _value(s::PartialHill, context) = partialHillResponse(_value(s.input, context), s.half_max_distance, s.hill_power)
@inline _value(s::Hill, context) = hillResponse(_value(s.input, context), s.half_max_distance, s.hill_power)
@inline _value(s::Linear{D}, context) where {D} = linearResponse(Val(D), _value(s.input, context), s.signal_min, s.signal_max, s.inverse_range)
@inline _value(s::Heaviside{D}, context) where {D} = heavisideResponse(Val(D), _value(s.input, context), s.threshold)
@inline _value(s::Aggregator{K,Nothing}, context) where {K} = Float64(aggregateResponse(Val(K), _values(s.inputs, context)))
@inline _value(s::Aggregator{:custom}, context) = isempty(s.inputs) ? 0.0 : Float64(s.custom(_values(s.inputs, context)))
_value(::Aggregator{:custom,Nothing}, context) =
    throw(UnsupportedRuleError("custom aggregator: pass its function to bindRule as `custom_aggregator`"))
@inline _value(m::Mediator, context) = _mediate(m, context, nothing)

#=
The values of the inputs of an aggregator, as a tuple. Generated so that it is
one expression per input whatever their number: `map` over a tuple is not
inferred past a few dozen elements.
=#
@generated function _values(inputs::T, context) where {T<:Tuple}
    return Expr(:tuple, (:(_value(getfield(inputs, $i), context)) for i in 1:fieldcount(T))...)
end

@inline _baseValue(own::Float64, base) = own
@inline _baseValue(::Nothing, base::Real) = Float64(base)
_baseValue(::Nothing, ::Nothing) = throw(ArgumentError("The mediator has no base value. Give it a base_value or, for the mediator of a rule, pass `base` to evaluateRule."))

@inline function _mediate(m::Mediator, context, base)
    D = _value(m.decreasing.aggregator, context)
    U = _value(m.increasing.aggregator, context)
    b_base = _baseValue(m.base_value, base)
    return _mediateResponse(m, D, U, something(m.decreasing.max_response, b_base), b_base, something(m.increasing.max_response, b_base))
end
@inline _mediateResponse(::Mediator{K,Nothing}, D, U, b_min, b_base, b_max) where {K} = Float64(mediateResponse(Val(K), D, U, b_min, b_base, b_max))
@inline _mediateResponse(m::Mediator{:custom}, D, U, b_min, b_base, b_max) = Float64(m.custom(D, U, b_min, b_base, b_max))
_mediateResponse(::Mediator{:custom,Nothing}, D, U, b_min, b_base, b_max) =
    throw(UnsupportedRuleError("custom mediator: pass its function to bindRule as `custom_mediator`"))

# Without a base value of its own, a setter takes the cell type's and a rate is 0.
@inline _fallbackBase(::BehaviorRule{:setter}, base) = base
@inline _fallbackBase(::BehaviorRule, base) = 0.0

"""
    evaluateSignal(signal::AbstractSignal, context) -> Float64

Return the value of `signal`. For a signal as read from a file, `context`
gives the raw signals: a dictionary from name to number, or a function of the
name; a name missing from a dictionary throws a [`MissingSignalError`](@ref).
For a signal with readers from [`bindRule`](@ref), `context` is passed to
them, untouched.

A `custom` aggregator or mediator without its function throws an
[`UnsupportedRuleError`](@ref), and a [`Mediator`](@ref) without a
`base_value` throws an `ArgumentError`; use [`evaluateRule`](@ref) for the
mediator of a rule.

# Examples
```jldoctest
julia> evaluateSignal(Hill("oxygen", 10, 2), Dict("oxygen" => 10.0))
0.5

julia> evaluateSignal(Aggregator(["a", Linear("b", 0, 4)]; kind=:sum), name -> 2.0)
2.5
```
"""
@inline evaluateSignal(signal::AbstractSignal, context) = _value(signal, context)

"""
    evaluateRule(rule::BehaviorRule, context; base=nothing) -> Float64
    evaluateRule(rule::BehaviorRule, context, base) -> Float64

Return the value of the mediator of `rule`, with `context` as in
[`evaluateSignal`](@ref). For a `:setter` this is the value of the behavior;
for an `:accumulator` or `:attenuator` it is the rate at which the behavior
moves. The result is not clamped: a rate can be negative.

`base` is the behavior's value for the cell type. A setter whose mediator has
no `base_value` uses it, and throws an `ArgumentError` without it. A max
response that was omitted is the base value.

Each shape of rule is its own type, so calling the rules of a cell type from a
list dispatches once per rule; everything inside the call is static. The form
with `base` as an argument has a fixed signature and return type for that
boundary, for example in a `FunctionWrapper{Float64,Tuple{Cell,Float64}}`.

# Examples
```jldoctest
julia> rule = BehaviorRule("cycle entry", Mediator(; increasing=Branch([PartialHill("oxygen", 10, 2)], 3.0)));

julia> evaluateRule(rule, Dict("oxygen" => 10.0); base=1.0)
2.0
```
"""
@inline evaluateRule(rule::BehaviorRule, context; base::Union{Nothing,Real}=nothing) = evaluateRule(rule, context, base)
@inline evaluateRule(rule::BehaviorRule, context, base::Union{Nothing,Real}) = _mediate(rule.mediator, context, _fallbackBase(rule, base))

#=
The behavior moves at `rate` toward the endpoint that the sign of the rate
selects: the exact solution of dy/dt = |rate|·(endpoint − y) after `dt`.
=#
@inline function _moveBehavior(rate::Float64, current::Float64, dt::Float64, base::Float64, saturation::Float64)
    iszero(rate) && return current # exactly, without the rounding of the formula
    endpoint = rate < 0 ? base : saturation
    return endpoint + (current - endpoint) * exp(-abs(rate) * dt)
end

@inline _endpoint(value::Real, ::String) = Float64(value)
_endpoint(::Nothing, problem::String) = throw(ArgumentError(problem))

"""
    advanceRule(rule::BehaviorRule, context, current::Real, dt::Real; base=nothing) -> Float64
    advanceRule(rule::BehaviorRule, context, current::Real, dt::Real, base) -> Float64

Return the value of the behavior of `rule` after a time `dt`, given its
`current` value. This is the value for a simulator to set, whatever the type
of the rule:

- `:setter`: the value of [`evaluateRule`](@ref). `current` and `dt` have no
  effect.
- `:accumulator` or `:attenuator`: `e + (current - e) * exp(-abs(r) * dt)`,
  where `r` is the rate from [`evaluateRule`](@ref). The endpoint `e` is the
  `behavior_saturation` of the rule when `r` is positive and its
  `behavior_base` when `r` is negative. A rate of `0` returns `current`.

`context` and `base` are as in [`evaluateRule`](@ref): `base` is the
behavior's value for the cell type, which is also the endpoint of a rate whose
rule has no `behavior_base`. An accumulator or attenuator needs both endpoints
and throws an `ArgumentError` without them, whatever its rate. When one of them
comes from `base`, check the two with [`validateBehaviorEndpoints`](@ref)
before the simulation starts.

`dt` is in the time unit of the rate. The rate is taken as constant over `dt`,
so two steps at the same rate give the same value as one step of twice the
length, and the behavior never passes the endpoint.

# Examples
```jldoctest
julia> rule = BehaviorRule("speed", Mediator(; increasing=Branch(["oxygen"], 0.5; kind=:sum)); type=:accumulator, behavior_saturation=4.0);

julia> advanceRule(rule, Dict("oxygen" => 1.0), 2.0, 2log(2); base=1.0) # the rate is 0.5, so half of the way to 4
3.0
```
"""
@inline advanceRule(rule::BehaviorRule, context, current::Real, dt::Real; base::Union{Nothing,Real}=nothing) = advanceRule(rule, context, current, dt, base)
@inline advanceRule(rule::BehaviorRule{:setter}, context, ::Real, ::Real, base::Union{Nothing,Real}) = evaluateRule(rule, context, base)
@inline function advanceRule(rule::BehaviorRule, context, current::Real, dt::Real, base::Union{Nothing,Real})
    behavior_base = _endpoint(something(rule.behavior_base, Some(base)), "The rule has no behavior base. Give it a behavior_base or pass `base` to advanceRule.")
    saturation = _endpoint(rule.behavior_saturation, "The rule has no behavior_saturation, which advanceRule needs for an accumulator or attenuator.")
    return _moveBehavior(evaluateRule(rule, context, base), Float64(current), Float64(dt), behavior_base, saturation)
end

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
    b_min = something(b_min, mediator.decreasing.max_response, _DEFAULT_B_MIN)
    b_base = something(b_base, mediator.base_value, _DEFAULT_B_BASE)
    b_max = something(b_max, mediator.increasing.max_response, _DEFAULT_B_MAX)
    return _mediateResponse(mediator, D, U, b_min, b_base, b_max)
end
