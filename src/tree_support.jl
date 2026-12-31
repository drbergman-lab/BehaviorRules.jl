export isIncreasing, aggregatorType, mediatorType, ruleType

#=
Support for the types of signals.jl and rules.jl: the helpers their
constructors call, the functions that read a type parameter, comparing
two trees, and the questions the rest of the package asks of any signal (what
is it written as, what are its inputs, and is it elementary).
=#

# ── Helpers for the constructors ─────────────────────────────────────────────

# An input given as a name is a raw signal.
_signal(input::AbstractSignal) = input
_signal(name::AbstractString) = RawSignal(name)

# The direction as the type parameter of a signal.
_directionSymbol(increasing::Bool) = increasing ? :increasing : :decreasing

#=
Check the parameters of a Hill-type signal and return the half-max that its
formula uses. Without a reference that is `half_max`. With one, the formula
acts on the distance from the reference, so it is the distance of `half_max`
from the reference. It is computed here, once, so that neither evaluating a
signal nor writing it to a file has to convert between the two.
=#
function _hillHalfMax(input::AbstractSignal, half_max::Real, hill_power::Real)
    input isa Reference || (throwOnError(validateHillParameters(half_max, hill_power)); return float(half_max))
    throwOnError(validateHillParameters(half_max, hill_power; reference=input.value, increasing=isIncreasing(input)))
    return referenceDifference(half_max, input.value; increasing=isIncreasing(input))
end

# The canonical name of a closed set as a Symbol, or an ArgumentError naming the choices.
function _kind(canonical::Function, choices, name::Union{Symbol,AbstractString}, what::AbstractString)
    found = canonical(String(name))
    isnothing(found) && throw(ArgumentError("Unknown $what '$name'. Expected one of $(join(choices, ", "))."))
    return Symbol(found)
end

# The inputs of an aggregator as a tuple of signals; a name is a raw signal.
function _signals(inputs)
    signals = AbstractSignal[]
    for input in inputs
        push!(signals, _signal(input))
    end
    return (signals...,)
end

# Only a `custom` aggregator or mediator has a function of its own.
_checkCustom(kind::Symbol, custom, what::AbstractString) =
    isnothing(custom) || kind === :custom || throw(ArgumentError("Only a custom $what takes a function, and this one is '$kind'."))

# ── Reading the type parameters ──────────────────────────────────────────────

"""
    isIncreasing(signal::Union{Reference,Linear,Heaviside}) -> Bool

Whether `signal` was made with `increasing=true`. The direction is a type
parameter, not a field.
"""
isIncreasing(::Union{Reference{:increasing},Linear{:increasing},Heaviside{:increasing}}) = true
isIncreasing(::Union{Reference{:decreasing},Linear{:decreasing},Heaviside{:decreasing}}) = false

"""
    aggregatorType(aggregator::Aggregator) -> Symbol

The name of the formula of `aggregator`, such as `:sum`; one of
[`aggregators`](@ref). It is a type parameter, not a field.
"""
aggregatorType(::Aggregator{K}) where {K} = K

"""
    mediatorType(mediator::Mediator) -> Symbol

The name of the formula of `mediator`, such as `:neutral`; one of
[`mediators`](@ref). It is a type parameter, not a field.
"""
mediatorType(::Mediator{K}) where {K} = K

"""
    ruleType(rule::BehaviorRule) -> Symbol

The type of `rule`: `:setter`, `:accumulator`, or `:attenuator`. It is a type
parameter, not a field.
"""
ruleType(::BehaviorRule{T}) where {T} = T

# ── Comparing trees ──────────────────────────────────────────────────────────

const _Node = Union{RawSignal,ConstantSignal,Reference,PartialHill,Hill,Linear,Heaviside,Aggregator,Branch,Mediator,
                    BehaviorRule,BehaviorRuleset,Rules}

# Two trees are equal when they are the same rules, not only when they are the same objects.
#! the type is part of the comparison: it holds the directions and the kinds
function Base.:(==)(a::_Node, b::_Node)
    typeof(a) === typeof(b) || return false
    for i in 1:nfields(a)
        getfield(a, i) == getfield(b, i) || return false
    end
    return true
end
function Base.hash(a::_Node, h::UInt)
    h = hash(typeof(a), h)
    for i in 1:nfields(a)
        h = hash(getfield(a, i), h)
    end
    return h
end

# ── Questions asked of any signal ────────────────────────────────────────────

# The signal type a node is written as.
_signalType(::RawSignal) = "identity"
_signalType(::Reference) = "identity"
_signalType(::ConstantSignal) = "constant"
_signalType(::PartialHill) = "partial_hill"
_signalType(::Hill) = "hill"
_signalType(::Linear) = "linear"
_signalType(::Heaviside) = "heaviside"
_signalType(::Aggregator) = "aggregator"
_signalType(::Mediator) = "mediator"

# The signals a node reads directly.
_inputs(::Union{RawSignal,ConstantSignal}) = ()
_inputs(s::Union{Reference,PartialHill,Hill,Linear,Heaviside}) = (s.input,)
_inputs(s::Aggregator) = s.inputs
_inputs(s::Mediator) = (s.decreasing.aggregator, s.increasing.aggregator)

_hasInputs(m::Mediator) = !isempty(m.decreasing.aggregator.inputs) || !isempty(m.increasing.aggregator.inputs)

#=
An elementary signal is one transformer of one raw signal, which is what a CSV
row holds and what a plot shows: the signal, its type, the raw signal, and the
reference if there is one. `_elementary` gives `nothing` for any other signal,
such as a transformer of an aggregator.
=#
struct _Elementary
    signal::AbstractSignal
    type::String
    raw::RawSignal
    reference::Union{Nothing,Reference}
end
function _elementary(s::AbstractSignal)
    raw = _namedInput(s)
    isnothing(raw) && return nothing
    reference = s isa Reference ? s : s isa Union{PartialHill,Hill} && s.input isa Reference ? s.input : nothing
    return _Elementary(s, _signalType(s), raw, reference)
end

# The elementary signals of a rule, increasing side first. Any other signal is left out.
function elementarySignals(rule::BehaviorRule)
    out = _Elementary[]
    for branch in (rule.mediator.increasing, rule.mediator.decreasing), input in branch.aggregator.inputs
        elementary = _elementary(input)
        isnothing(elementary) || push!(out, elementary)
    end
    return out
end
