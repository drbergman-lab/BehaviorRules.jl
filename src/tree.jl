export AbstractSignal, RawSignal, ConstantSignal, Reference
export PartialHill, Hill, Linear, Heaviside
export Aggregator, Branch, Mediator
export BehaviorRule, BehaviorRuleset, Rules

#=
The rules as a tree. A signal is a raw signal, a constant, a transformer of
another signal, or a combination of signals. Every constructor checks its
arguments and throws an ArgumentError, so a tree that exists is valid on its
own; validateRules adds the checks that need a whole rule or a profile.

Everything that selects a formula is a type parameter, set by the constructor:
the direction of a signal (`:increasing` or `:decreasing`), the kind of an
aggregator or mediator, the type of a rule, and the type of every input. A
rule is therefore one concrete type all the way down, and evaluating it
compiles to one method with the formulas already chosen. The constructors
take the same arguments as if these were fields, and `signal.increasing`,
`aggregator.kind`, `mediator.kind`, and `rule.type` read them back.
=#

"""
    AbstractSignal

Supertype of every node that produces a number from the state of a cell:
[`RawSignal`](@ref), [`ConstantSignal`](@ref), [`Reference`](@ref), the
transformers [`PartialHill`](@ref), [`Hill`](@ref), [`Linear`](@ref), and
[`Heaviside`](@ref), and the combinations [`Aggregator`](@ref) and
[`Mediator`](@ref).
"""
abstract type AbstractSignal end

"""
    RawSignal(name::AbstractString, applies_to_dead::Bool=false)

A signal read from the simulator by `name`, such as `"oxygen"`. The name is
not interpreted here. `applies_to_dead` says whether the signal is defined for
a dead cell.

Used directly as an input, a raw signal is the `identity` transformer.

The field `reader` is the simulator's function for reading the signal, which
[`bindRule`](@ref) sets; it is `nothing` in a rule as read from a file.
"""
struct RawSignal{F} <: AbstractSignal
    name::String
    applies_to_dead::Bool
    reader::F
    function RawSignal(name::AbstractString, applies_to_dead::Bool=false, reader=nothing)
        isempty(strip(name)) && throw(ArgumentError("A raw signal must have a name."))
        return new{typeof(reader)}(name, applies_to_dead, reader)
    end
end

"""
    ConstantSignal(value::Real)

A signal with a fixed, finite value. It applies to dead cells.
"""
struct ConstantSignal <: AbstractSignal
    value::Float64
    function ConstantSignal(value::Real)
        isfinite(value) || throw(ArgumentError("A constant signal must be finite, got $value."))
        return new(value)
    end
end

_signal(input::AbstractSignal) = input
_signal(name::AbstractString) = RawSignal(name)

_directionSymbol(increasing::Bool) = increasing ? :increasing : :decreasing

"""
    Reference(input, value::Real; increasing::Bool=true)

The distance of `input` from a fixed `value`, in one direction: `input - value`
if `increasing` and `value - input` otherwise, and `0` where that is negative.
See [`referenceDifference`](@ref).

`input` is a signal or, as for every transformer, the name of a raw signal.
A transformer applied to a `Reference` acts on that distance.
"""
struct Reference{D,I<:AbstractSignal} <: AbstractSignal
    input::I
    value::Float64
    function Reference(@nospecialize(input::AbstractSignal), value::Real, increasing::Bool)
        isfinite(value) || throw(ArgumentError("A reference value must be finite, got $value."))
        return new{_directionSymbol(increasing),typeof(input)}(input, value)
    end
end
Reference(input, value::Real; increasing::Bool=true) = Reference(_signal(input), value, increasing)

#=
Check the parameters of a Hill-type signal and return the half-max that its
formula uses. Without a reference that is `half_max`. With one, the formula
acts on the distance from the reference, so it is the distance of `half_max`
from the reference. It is computed here, once, so that neither evaluating a
signal nor writing it to a file has to convert between the two.
=#
function _hillHalfMax(@nospecialize(input::AbstractSignal), half_max::Real, hill_power::Real)
    input isa Reference || (throwOnError(validateHillParameters(half_max, hill_power)); return float(half_max))
    throwOnError(validateHillParameters(half_max, hill_power; reference=input.value, increasing=input.increasing))
    return referenceDifference(half_max, input.value; increasing=input.increasing)
end

"""
    PartialHill(input, half_max::Real, hill_power::Real)

The `partial_hill` transformer of `input`: [`partialHillResponse`](@ref). It
is unbounded, and is meant for the `multivariate_hill` aggregator, which
saturates the sum.

`half_max` is as for [`Hill`](@ref).
"""
struct PartialHill{I<:AbstractSignal} <: AbstractSignal
    input::I
    half_max::Float64
    hill_power::Float64
    half_max_distance::Float64
    function PartialHill(@nospecialize(input::AbstractSignal), half_max::Real, hill_power::Real)
        return new{typeof(input)}(input, half_max, hill_power, _hillHalfMax(input, half_max, hill_power))
    end
end
PartialHill(input::AbstractString, half_max::Real, hill_power::Real) = PartialHill(_signal(input), half_max, hill_power)

"""
    Hill(input, half_max::Real, hill_power::Real)

The `hill` transformer of `input`: [`hillResponse`](@ref), which is `0.5` at
`half_max` and approaches `1`.

`half_max` is the value at which the response is half, exactly as a file gives
it. If `input` is a [`Reference`](@ref), it is a value of the signal the
reference is taken from, on the side of the reference its direction names:
`Hill(Reference("oxygen", 5), 15, 2)` is `0.5` at an oxygen of `15`. The field
`half_max_distance` is what the formula then uses, the distance of `half_max`
from the reference (`10` here), computed once in the constructor; without a
reference it equals `half_max`.
"""
struct Hill{I<:AbstractSignal} <: AbstractSignal
    input::I
    half_max::Float64
    hill_power::Float64
    half_max_distance::Float64
    function Hill(@nospecialize(input::AbstractSignal), half_max::Real, hill_power::Real)
        return new{typeof(input)}(input, half_max, hill_power, _hillHalfMax(input, half_max, hill_power))
    end
end
Hill(input::AbstractString, half_max::Real, hill_power::Real) = Hill(_signal(input), half_max, hill_power)

"""
    Linear(input, signal_min::Real, signal_max::Real; increasing::Bool=true)

The `linear` transformer of `input`: [`linearResponse`](@ref), which goes from
`0` at `signal_min` to `1` at `signal_max`, or from `1` to `0` if not
`increasing`.

The field `inverse_range` is [`inverseRange`](@ref)`(signal_min, signal_max)`,
computed once here so that evaluating the signal multiplies instead of divides.
"""
struct Linear{D,I<:AbstractSignal} <: AbstractSignal
    input::I
    signal_min::Float64
    signal_max::Float64
    inverse_range::Float64
    function Linear(@nospecialize(input::AbstractSignal), signal_min::Real, signal_max::Real, increasing::Bool)
        throwOnError(validateLinearParameters(signal_min, signal_max))
        return new{_directionSymbol(increasing),typeof(input)}(input, signal_min, signal_max, inverseRange(signal_min, signal_max))
    end
end
Linear(input, signal_min::Real, signal_max::Real; increasing::Bool=true) = Linear(_signal(input), signal_min, signal_max, increasing)

"""
    Heaviside(input, threshold::Real; increasing::Bool=true)

The `heaviside` transformer of `input`: [`heavisideResponse`](@ref), which is
`1` at and above `threshold`, or at and below it if not `increasing`.
"""
struct Heaviside{D,I<:AbstractSignal} <: AbstractSignal
    input::I
    threshold::Float64
    function Heaviside(@nospecialize(input::AbstractSignal), threshold::Real, increasing::Bool)
        throwOnError(validateHeavisideParameters(threshold))
        return new{_directionSymbol(increasing),typeof(input)}(input, threshold)
    end
end
Heaviside(input, threshold::Real; increasing::Bool=true) = Heaviside(_signal(input), threshold, increasing)

# The canonical name of a closed set as a Symbol, or an ArgumentError naming the choices.
function _kind(canonical::Function, choices, name::Union{Symbol,AbstractString}, what::AbstractString)
    found = canonical(String(name))
    isnothing(found) && throw(ArgumentError("Unknown $what '$name'. Expected one of $(join(choices, ", "))."))
    return Symbol(found)
end

#=
The constructors below take their inputs with `@nospecialize`: they only store
them, so they are compiled once instead of once for every type of input.
=#

# The inputs of an aggregator as a tuple of signals; a name is a raw signal.
function _signals(@nospecialize(inputs))
    signals = AbstractSignal[]
    for input in inputs
        push!(signals, _signal(input))
    end
    return (signals...,)
end

# Only a `custom` aggregator or mediator has a function of its own.
_checkCustom(kind::Symbol, @nospecialize(custom), what::AbstractString) =
    isnothing(custom) || kind === :custom || throw(ArgumentError("Only a custom $what takes a function, and this one is '$kind'."))

"""
    Aggregator(inputs=(); kind=:multivariate_hill)
    Aggregator(kind, inputs, custom=nothing)

A signal that reduces the values of its `inputs` to one number with the
formula named `kind`; see [`aggregateResponse`](@ref) for the names. `kind` is
a `Symbol` or a string in any accepted spelling. `inputs` is a vector or tuple
of signals and names of raw signals, and is stored as a tuple. With no inputs
the value is `0`.

A `:custom` aggregator is computed by the function `custom`, called with the
tuple of the values of the inputs; [`bindRule`](@ref) can set it.
"""
struct Aggregator{K,F,T<:Tuple} <: AbstractSignal
    inputs::T
    custom::F
    function Aggregator(kind::Union{Symbol,AbstractString}, @nospecialize(inputs::Tuple), @nospecialize(custom=nothing))
        kind = _kind(canonicalAggregator, aggregators(), kind, "aggregator")
        _checkCustom(kind, custom, "aggregator")
        inputs = _signals(inputs)
        return new{kind,typeof(custom),typeof(inputs)}(inputs, custom)
    end
end
Aggregator(kind::Union{Symbol,AbstractString}, inputs::AbstractVector, @nospecialize(custom=nothing)) = Aggregator(kind, _signals(inputs), custom)
Aggregator(inputs::Union{Tuple,AbstractVector}=(); kind::Union{Symbol,AbstractString}=first(aggregators())) = Aggregator(kind, inputs)

"""
    Branch(inputs=(), max_response=nothing; kind=:multivariate_hill)
    Branch(aggregator::Aggregator, max_response=nothing)

One side of a [`Mediator`](@ref): the signals that decrease the behavior or
those that increase it, combined by an [`Aggregator`](@ref), and the response
the mediator reaches when that side is fully on. A `max_response` of `nothing`
means the base value, so that side changes nothing.
"""
struct Branch{A<:Aggregator}
    aggregator::A
    max_response::Union{Nothing,Float64}
    function Branch(@nospecialize(aggregator::Aggregator), max_response::Union{Nothing,Real}=nothing)
        isnothing(max_response) || isfinite(max_response) || throw(ArgumentError("A max response must be finite, got $max_response."))
        return new{typeof(aggregator)}(aggregator, max_response)
    end
end
Branch(inputs::Union{Tuple,AbstractVector}=(), max_response::Union{Nothing,Real}=nothing; kind::Union{Symbol,AbstractString}=first(aggregators())) =
    Branch(Aggregator(kind, inputs), max_response)

"""
    Mediator(; kind=:decreasing_dominant, decreasing=Branch(), increasing=Branch(), base_value=nothing)
    Mediator(kind, decreasing::Branch, increasing::Branch, base_value, custom=nothing)

A signal that combines a decreasing and an increasing [`Branch`](@ref) around
a base value with the formula named `kind`; see [`mediateResponse`](@ref).
The three responses must satisfy
`decreasing.max_response ≤ base_value ≤ increasing.max_response`.

The mediator of a [`BehaviorRule`](@ref) may leave `base_value` as `nothing`:
the base is then the behavior's value for the cell type, which the simulator
supplies. A mediator used as an input of another signal needs a `base_value`.

A `:custom` mediator is computed by the function `custom`, called as
`custom(D, U, b_min, b_base, b_max)`; [`bindRule`](@ref) can set it.
"""
struct Mediator{K,F,D<:Branch,U<:Branch} <: AbstractSignal
    decreasing::D
    increasing::U
    base_value::Union{Nothing,Float64}
    custom::F
    function Mediator(kind::Union{Symbol,AbstractString}, @nospecialize(decreasing::Branch), @nospecialize(increasing::Branch),
                      base_value::Union{Nothing,Real}, @nospecialize(custom=nothing))
        isnothing(base_value) || isfinite(base_value) || throw(ArgumentError("A base value must be finite, got $base_value."))
        throwOnError(validateResponseLimits(decreasing.max_response, base_value, increasing.max_response))
        kind = _kind(canonicalMediator, mediators(), kind, "mediator")
        _checkCustom(kind, custom, "mediator")
        return new{kind,typeof(custom),typeof(decreasing),typeof(increasing)}(decreasing, increasing, base_value, custom)
    end
end
Mediator(; kind::Union{Symbol,AbstractString}=first(mediators()), decreasing::Branch=Branch(), increasing::Branch=Branch(),
         base_value::Union{Nothing,Real}=nothing) = Mediator(kind, decreasing, increasing, base_value)

"""
    BehaviorRule(behavior::AbstractString, mediator::Mediator; type=:setter,
                 behavior_base=nothing, behavior_saturation=nothing)

The rule for one behavior of one cell type. `behavior` is the simulator's name
for it, such as `"cycle entry"`, and is not interpreted here.

`type` says what the mediator's value means:

- `:setter`: the value of the behavior.
- `:accumulator` or `:attenuator`: the rate at which the behavior moves, toward
  `behavior_saturation` when positive and toward `behavior_base` when negative.
  An omitted `base_value` of the mediator is then a rate of `0`, and an omitted
  `behavior_base` is the behavior's value for the cell type.

The two endpoints are checked by [`validateBehaviorEndpoints`](@ref).

Each shape of rule is its own type, so the rules of a cell type are held in a
`Vector{BehaviorRule}`, whose element type is abstract.
"""
struct BehaviorRule{T,M<:Mediator}
    behavior::String
    mediator::M
    behavior_base::Union{Nothing,Float64}
    behavior_saturation::Union{Nothing,Float64}
    function BehaviorRule(behavior::AbstractString, type::Union{Symbol,AbstractString}, @nospecialize(mediator::Mediator),
                          behavior_base::Union{Nothing,Real}, behavior_saturation::Union{Nothing,Real})
        isempty(strip(behavior)) && throw(ArgumentError("A rule must name its behavior."))
        type = _kind(canonicalBehaviorType, behaviorTypes(), type, "behavior type")
        throwOnError(validateBehaviorEndpoints(String(type), behavior_base, behavior_saturation))
        return new{type,typeof(mediator)}(behavior, mediator, behavior_base, behavior_saturation)
    end
end
BehaviorRule(behavior::AbstractString, mediator::Mediator; type::Union{Symbol,AbstractString}=first(behaviorTypes()),
             behavior_base::Union{Nothing,Real}=nothing, behavior_saturation::Union{Nothing,Real}=nothing) =
    BehaviorRule(behavior, type, mediator, behavior_base, behavior_saturation)

# What is a type parameter reads as if it were a field: `signal.increasing`, `aggregator.kind`, `mediator.kind`, `rule.type`.
const _Directed{D} = Union{Reference{D},Linear{D},Heaviside{D}}
const _Kinded{K} = Union{Aggregator{K},Mediator{K}}
_firstParameter(@nospecialize(x)) = typeof(x).parameters[1]
@inline Base.getproperty(@nospecialize(s::_Directed), name::Symbol) = name === :increasing ? _firstParameter(s) === :increasing : getfield(s, name)
@inline Base.getproperty(@nospecialize(s::_Kinded), name::Symbol) = name === :kind ? _firstParameter(s)::Symbol : getfield(s, name)
@inline Base.getproperty(@nospecialize(rule::BehaviorRule), name::Symbol) = name === :type ? _firstParameter(rule)::Symbol : getfield(rule, name)
Base.propertynames(@nospecialize(s::_Directed)) = (fieldnames(typeof(s))..., :increasing)
Base.propertynames(@nospecialize(s::_Kinded)) = (:kind, fieldnames(typeof(s))...)
Base.propertynames(@nospecialize(rule::BehaviorRule)) = (:type, fieldnames(typeof(rule))...)

"""
    BehaviorRuleset(cell_type::AbstractString, rules::Vector{BehaviorRule})

The rules of one cell type, at most one per behavior.
"""
struct BehaviorRuleset
    cell_type::String
    rules::Vector{BehaviorRule}
    function BehaviorRuleset(cell_type::AbstractString, rules::AbstractVector=BehaviorRule[])
        isempty(strip(cell_type)) && throw(ArgumentError("A ruleset must name its cell type."))
        return new(cell_type, convert(Vector{BehaviorRule}, rules))
    end
end

"""
    Rules(rulesets::Vector{BehaviorRuleset}; dead_cells=:drop)

All the rules of a model: one [`BehaviorRuleset`](@ref) per cell type, and the
`dead_cells` attribute of the file, `:drop` or `:zero_response`, which
[`deadCellRule`](@ref) explains. This is what [`readRules`](@ref) returns and
[`writeRules`](@ref) takes.

A `Rules` can be used as the list of its rulesets: `length(rules)`, `rules[1]`,
and `for ruleset in rules` all work.
"""
struct Rules
    rulesets::Vector{BehaviorRuleset}
    dead_cells::Symbol
    function Rules(rulesets::AbstractVector, dead_cells::Union{Symbol,AbstractString})
        return new(convert(Vector{BehaviorRuleset}, rulesets), _kind(canonicalDeadCellPolicy, deadCellPolicies(), dead_cells, "dead-cell policy"))
    end
end
Rules(rulesets::AbstractVector=BehaviorRuleset[]; dead_cells::Union{Symbol,AbstractString}=first(deadCellPolicies())) = Rules(rulesets, dead_cells)

Base.length(rules::Rules) = length(rules.rulesets)
Base.eltype(::Type{Rules}) = BehaviorRuleset
Base.iterate(rules::Rules, state...) = iterate(rules.rulesets, state...)
Base.getindex(rules::Rules, i) = rules.rulesets[i]
Base.firstindex(rules::Rules) = firstindex(rules.rulesets)
Base.lastindex(rules::Rules) = lastindex(rules.rulesets)
Base.keys(rules::Rules) = keys(rules.rulesets)

const _Node = Union{RawSignal,ConstantSignal,Reference,PartialHill,Hill,Linear,Heaviside,Aggregator,Branch,Mediator,
                    BehaviorRule,BehaviorRuleset,Rules}

# Two trees are equal when they are the same rules, not only when they are the same objects.
#! the type is part of the comparison: it holds the directions and the kinds
function Base.:(==)(@nospecialize(a::_Node), @nospecialize(b::_Node))
    typeof(a) === typeof(b) || return false
    for i in 1:nfields(a)
        getfield(a, i) == getfield(b, i) || return false
    end
    return true
end
function Base.hash(@nospecialize(a::_Node), h::UInt)
    h = hash(typeof(a), h)
    for i in 1:nfields(a)
        h = hash(getfield(a, i), h)
    end
    return h
end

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
_inputs(@nospecialize(s::Union{Reference,PartialHill,Hill,Linear,Heaviside})) = (s.input,)
_inputs(@nospecialize(s::Aggregator)) = s.inputs
_inputs(@nospecialize(s::Mediator)) = (s.decreasing.aggregator, s.increasing.aggregator)

_hasInputs(@nospecialize(m::Mediator)) = !isempty(m.decreasing.aggregator.inputs) || !isempty(m.increasing.aggregator.inputs)
