export BoundRule, bindRule

#=
A rule as a simulator evaluates it: for every agent, at every step. The tree
in tree.jl is made to be read, written, and inspected, so its fields are
abstract and its kinds and directions are values. `bindRule` turns a rule into
one whose every part is in its type: the direction of a signal, the kind of
an aggregator or mediator, the inputs of an aggregator as a tuple, and the
caller's own function for reading each raw signal. Julia then compiles one
method for the whole rule, with the formulas chosen at compile time, no
dispatch at run time, and no allocation.

The types here mirror those of the tree and are internal: a `BoundRule` is
made by `bindRule` and used by `evaluateRule`.
=#

struct BoundRaw{F}
    get::F
end

struct BoundConstant
    value::Float64
end

struct BoundReference{D,I}
    input::I
    value::Float64
end

struct BoundPartialHill{I}
    input::I
    half_max::Float64
    hill_power::Float64
end

struct BoundHill{I}
    input::I
    half_max::Float64
    hill_power::Float64
end

struct BoundLinear{D,I}
    input::I
    signal_min::Float64
    signal_max::Float64
    inverse_range::Float64
end

struct BoundHeaviside{D,I}
    input::I
    threshold::Float64
end

# `K` is the kind, or for a `custom` aggregator the type of the caller's function, which is then `f`.
struct BoundAggregator{K,F,T<:Tuple}
    f::F
    inputs::T
end

#=
`A`, `B`, and `C` are each `Float64` or `Nothing`, so whether a limit or the
base was given is known at compile time. `F` is as in `BoundAggregator`.
=#
struct BoundMediator{K,F,D,U,A<:Union{Nothing,Float64},B<:Union{Nothing,Float64},C<:Union{Nothing,Float64}}
    f::F
    decreasing::D
    increasing::U
    decreasing_max::A
    base_value::B
    increasing_max::C
end

"""
    BoundRule

A [`BehaviorRule`](@ref) made ready for fast, repeated evaluation by
[`bindRule`](@ref). Evaluate it with [`evaluateRule`](@ref)`(bound, context; base)`.
The rule it was made from is the field `rule`.

A `BoundRule` is immutable and holds no working storage, so one can be shared
by every agent of a cell type and by every thread.
"""
struct BoundRule{T,M<:BoundMediator}
    rule::BehaviorRule
    mediator::M
end

Base.show(io::IO, bound::BoundRule) =
    print(io, "BoundRule(", repr(bound.rule.behavior), ", :", bound.rule.type, ", ", length(rawSignalNames(bound.rule)), " raw signals)")
Base.show(io::IO, ::MIME"text/plain", bound::BoundRule) = show(io, bound)

struct _Binder{A,F,G}
    accessor::A
    custom_aggregator::F
    custom_mediator::G
end

_directionSymbol(increasing::Bool) = increasing ? :increasing : :decreasing

function _bind(b::_Binder, s::RawSignal)
    get = b.accessor(s.name)
    isnothing(get) && throw(MissingSignalError(s.name))
    return BoundRaw(get)
end
_bind(::_Binder, s::ConstantSignal) = BoundConstant(s.value)
function _bind(b::_Binder, s::Reference)
    input = _bind(b, s.input)
    return BoundReference{_directionSymbol(s.increasing),typeof(input)}(input, s.value)
end
_bind(b::_Binder, s::PartialHill) = BoundPartialHill(_bind(b, s.input), s.half_max_distance, s.hill_power)
_bind(b::_Binder, s::Hill) = BoundHill(_bind(b, s.input), s.half_max_distance, s.hill_power)
function _bind(b::_Binder, s::Linear)
    input = _bind(b, s.input)
    return BoundLinear{_directionSymbol(s.increasing),typeof(input)}(input, s.signal_min, s.signal_max, s.inverse_range)
end
function _bind(b::_Binder, s::Heaviside)
    input = _bind(b, s.input)
    return BoundHeaviside{_directionSymbol(s.increasing),typeof(input)}(input, s.threshold)
end
function _bind(b::_Binder, s::Aggregator)
    inputs = Tuple(_bind(b, input) for input in s.inputs)
    f = s.kind === :custom ? b.custom_aggregator : nothing
    s.kind === :custom && isnothing(f) &&
        throw(UnsupportedRuleError("custom aggregator: pass its function to bindRule as `custom_aggregator`"))
    return BoundAggregator{s.kind,typeof(f),typeof(inputs)}(f, inputs)
end
_bind(b::_Binder, m::Mediator) = _bind(b, m, true)
function _bind(b::_Binder, m::Mediator, is_input::Bool)
    is_input && isnothing(m.base_value) &&
        throw(ArgumentError("A mediator used as an input has no behavior to take a base value from, so it must have a base_value."))
    f = m.kind === :custom ? b.custom_mediator : nothing
    m.kind === :custom && isnothing(f) &&
        throw(UnsupportedRuleError("custom mediator: pass its function to bindRule as `custom_mediator`"))
    decreasing, increasing = _bind(b, m.decreasing.aggregator), _bind(b, m.increasing.aggregator)
    limits = (m.decreasing.max_response, m.base_value, m.increasing.max_response)
    return BoundMediator{m.kind,typeof(f),typeof(decreasing),typeof(increasing),map(typeof, limits)...}(f, decreasing, increasing, limits...)
end

"""
    bindRule(rule::BehaviorRule, accessor; custom_aggregator=nothing, custom_mediator=nothing) -> BoundRule

Make `rule` ready to be evaluated many times, as a simulator does for every
agent at every step.

`accessor(name)` is called once for each [`RawSignal`](@ref) of the rule and
returns the function that reads that signal: `read(context)` gives its value,
any `Real`, where `context` is whatever [`evaluateRule`](@ref) is later given,
such as a cell. Only `accessor` is called here, never the functions it
returns, so a rule can be bound before there is anything to read. If
`accessor(name)` returns `nothing`, a [`MissingSignalError`](@ref) is thrown.

Everything that selects a formula becomes part of the type of the result: the
direction of each signal, the kind of each aggregator and mediator, the number
and types of the inputs, and the type of each reading function. Evaluating
the result therefore involves no dispatch at run time and allocates nothing,
provided the reading functions do not.

A `custom` aggregator or mediator is computed by the functions given here:
`custom_aggregator(xs)` for the tuple `xs` of the values of its inputs, and
`custom_mediator(D, U, b_min, b_base, b_max)` as in [`mediateResponse`](@ref).
Without them such a rule throws an [`UnsupportedRuleError`](@ref).

A simulator that evaluates a separate rule for dead cells can bind what
[`deadCellRule`](@ref) returns; `bindRule(nothing, accessor)` is `nothing`,
for when no rule is left.

# Examples
```jldoctest
julia> rule = BehaviorRule("cycle entry", Mediator(; increasing=Branch([PartialHill("oxygen", 10, 2)], 3.0)));

julia> bound = bindRule(rule, name -> (cell -> cell[Symbol(name)]))
BoundRule("cycle entry", :setter, 1 raw signals)

julia> evaluateRule(bound, (oxygen=10.0, pressure=0.2); base=1.0)
2.0
```
"""
function bindRule(rule::BehaviorRule, accessor; custom_aggregator=nothing, custom_mediator=nothing)
    mediator = _bind(_Binder(accessor, custom_aggregator, custom_mediator), rule.mediator, false)
    return BoundRule{rule.type,typeof(mediator)}(rule, mediator)
end
bindRule(::Nothing, accessor; kwargs...) = nothing

@inline _value(s::BoundRaw, context) = Float64(s.get(context))
@inline _value(s::BoundConstant, context) = s.value
@inline _value(s::BoundReference{D}, context) where {D} = referenceDifference(Val(D), _value(s.input, context), s.value)
@inline _value(s::BoundPartialHill, context) = partialHillResponse(_value(s.input, context), s.half_max, s.hill_power)
@inline _value(s::BoundHill, context) = hillResponse(_value(s.input, context), s.half_max, s.hill_power)
@inline _value(s::BoundLinear{D}, context) where {D} =
    linearResponse(Val(D), _value(s.input, context), s.signal_min, s.signal_max, s.inverse_range)
@inline _value(s::BoundHeaviside{D}, context) where {D} = heavisideResponse(Val(D), _value(s.input, context), s.threshold)
@inline _value(s::BoundAggregator{K,Nothing}, context) where {K} = Float64(aggregateResponse(Val(K), _values(s.inputs, context)))
@inline _value(s::BoundAggregator{:custom}, context) = Float64(s.f(_values(s.inputs, context)))
@inline _value(m::BoundMediator, context) = _mediate(m, context, nothing)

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
_baseValue(::Nothing, ::Nothing) = throw(ArgumentError("The rule has no base value. Pass `base`, the value of the behavior for the cell type, to evaluateRule."))

@inline function _mediate(m::BoundMediator, context, base)
    D = _value(m.decreasing, context)
    U = _value(m.increasing, context)
    b_base = _baseValue(m.base_value, base)
    return _mediateResponse(m, D, U, something(m.decreasing_max, b_base), b_base, something(m.increasing_max, b_base))
end
@inline _mediateResponse(::BoundMediator{K,Nothing}, D, U, b_min, b_base, b_max) where {K} = Float64(mediateResponse(Val(K), D, U, b_min, b_base, b_max))
@inline _mediateResponse(m::BoundMediator{:custom}, D, U, b_min, b_base, b_max) = Float64(m.f(D, U, b_min, b_base, b_max))

# Without a base value of its own, a setter takes the cell type's and a rate is 0.
@inline _fallbackBase(::BoundRule{:setter}, base) = base
@inline _fallbackBase(::BoundRule, base) = 0.0

"""
    evaluateRule(bound::BoundRule, context; base=nothing) -> Float64
    evaluateRule(bound::BoundRule, context, base) -> Float64

Evaluate a rule made by [`bindRule`](@ref). `context` is passed, untouched, to
the functions that read the raw signals. The result and `base` are as for
`evaluateRule(rule, values; base)`, and the result is not clamped: a rate can
be negative.

Each shape of rule is its own type, so a list of the rules of a cell type has
an abstract element type, and calling them from it dispatches once per rule.
The form with `base` as an argument has a fixed signature and return type for
that boundary, for example in a `FunctionWrapper{Float64,Tuple{Cell,Float64}}`;
everything inside the call is static.
"""
@inline evaluateRule(bound::BoundRule, context; base::Union{Nothing,Real}=nothing) = evaluateRule(bound, context, base)
@inline evaluateRule(bound::BoundRule, context, base::Union{Nothing,Real}) =
    _mediate(bound.mediator, context, _fallbackBase(bound, base))
