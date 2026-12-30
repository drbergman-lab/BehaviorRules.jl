export AbstractSignal, RawSignal, ConstantSignal, Reference
export PartialHill, Hill, Linear, Heaviside
export Aggregator, Branch, Mediator
export BehaviorRule, BehaviorRuleset, Rules

#=
The rules as a tree. A signal is a raw signal, a constant, a transformer of
another signal, or a combination of signals. Every constructor checks its
arguments and throws an ArgumentError, so a tree that exists is valid on its
own; validateRules adds the checks that need a whole rule or a profile.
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
a dead cell; see [`deadCellRule`](@ref).

Used directly as an input, a raw signal is the `identity` transformer.
"""
struct RawSignal <: AbstractSignal
    name::String
    applies_to_dead::Bool
    function RawSignal(name::AbstractString, applies_to_dead::Bool=false)
        isempty(strip(name)) && throw(ArgumentError("A raw signal must have a name."))
        return new(name, applies_to_dead)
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

"""
    Reference(input, value::Real; increasing::Bool=true)

The distance of `input` from a fixed `value`, in one direction: `input - value`
if `increasing` and `value - input` otherwise, and `0` where that is negative.
See [`referenceDifference`](@ref).

`input` is a signal or, as for every transformer, the name of a raw signal.
A transformer applied to a `Reference` measures its parameters from the
reference: `Hill(Reference("oxygen", 5), 10, 2)` is half its maximum at an
oxygen of 15.
"""
struct Reference <: AbstractSignal
    input::AbstractSignal
    value::Float64
    increasing::Bool
    function Reference(input::AbstractSignal, value::Real, increasing::Bool)
        isfinite(value) || throw(ArgumentError("A reference value must be finite, got $value."))
        return new(input, value, increasing)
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
function _hillHalfMax(input::AbstractSignal, half_max::Real, hill_power::Real)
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
struct PartialHill <: AbstractSignal
    input::AbstractSignal
    half_max::Float64
    hill_power::Float64
    half_max_distance::Float64
    function PartialHill(input::AbstractSignal, half_max::Real, hill_power::Real)
        return new(input, half_max, hill_power, _hillHalfMax(input, half_max, hill_power))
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
struct Hill <: AbstractSignal
    input::AbstractSignal
    half_max::Float64
    hill_power::Float64
    half_max_distance::Float64
    function Hill(input::AbstractSignal, half_max::Real, hill_power::Real)
        return new(input, half_max, hill_power, _hillHalfMax(input, half_max, hill_power))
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
struct Linear <: AbstractSignal
    input::AbstractSignal
    signal_min::Float64
    signal_max::Float64
    inverse_range::Float64
    increasing::Bool
    function Linear(input::AbstractSignal, signal_min::Real, signal_max::Real, increasing::Bool)
        throwOnError(validateLinearParameters(signal_min, signal_max))
        return new(input, signal_min, signal_max, inverseRange(signal_min, signal_max), increasing)
    end
end
Linear(input, signal_min::Real, signal_max::Real; increasing::Bool=true) = Linear(_signal(input), signal_min, signal_max, increasing)

"""
    Heaviside(input, threshold::Real; increasing::Bool=true)

The `heaviside` transformer of `input`: [`heavisideResponse`](@ref), which is
`1` at and above `threshold`, or at and below it if not `increasing`.
"""
struct Heaviside <: AbstractSignal
    input::AbstractSignal
    threshold::Float64
    increasing::Bool
    function Heaviside(input::AbstractSignal, threshold::Real, increasing::Bool)
        throwOnError(validateHeavisideParameters(threshold))
        return new(input, threshold, increasing)
    end
end
Heaviside(input, threshold::Real; increasing::Bool=true) = Heaviside(_signal(input), threshold, increasing)

# The canonical name of a closed set as a Symbol, or an ArgumentError naming the choices.
function _kind(canonical::Function, choices, name::Union{Symbol,AbstractString}, what::AbstractString)
    found = canonical(String(name))
    isnothing(found) && throw(ArgumentError("Unknown $what '$name'. Expected one of $(join(choices, ", "))."))
    return Symbol(found)
end

"""
    Aggregator(inputs=AbstractSignal[]; kind=:multivariate_hill)
    Aggregator(kind, inputs)

A signal that reduces the values of its `inputs` to one number with the
formula named `kind`; see [`aggregateResponse`](@ref) for the names. `kind` is
a `Symbol` or a string in any accepted spelling and is stored as the canonical
`Symbol`. An input is a signal or the name of a raw signal. With no inputs the
value is `0`.
"""
struct Aggregator <: AbstractSignal
    kind::Symbol
    inputs::Vector{AbstractSignal}
    function Aggregator(kind::Union{Symbol,AbstractString}, inputs::AbstractVector)
        return new(_kind(canonicalAggregator, aggregators(), kind, "aggregator"), AbstractSignal[_signal(input) for input in inputs])
    end
end
Aggregator(inputs::AbstractVector=AbstractSignal[]; kind::Union{Symbol,AbstractString}=first(aggregators())) = Aggregator(kind, inputs)

"""
    Branch(inputs=AbstractSignal[], max_response=nothing; kind=:multivariate_hill)
    Branch(aggregator::Aggregator, max_response=nothing)

One side of a [`Mediator`](@ref): the signals that decrease the behavior or
those that increase it, combined by an [`Aggregator`](@ref), and the response
the mediator reaches when that side is fully on. A `max_response` of `nothing`
means the base value, so that side changes nothing.
"""
struct Branch
    aggregator::Aggregator
    max_response::Union{Nothing,Float64}
    function Branch(aggregator::Aggregator, max_response::Union{Nothing,Real}=nothing)
        isnothing(max_response) || isfinite(max_response) || throw(ArgumentError("A max response must be finite, got $max_response."))
        return new(aggregator, max_response)
    end
end
Branch(inputs::AbstractVector=AbstractSignal[], max_response::Union{Nothing,Real}=nothing; kind::Union{Symbol,AbstractString}=first(aggregators())) =
    Branch(Aggregator(kind, inputs), max_response)

"""
    Mediator(; kind=:decreasing_dominant, decreasing=Branch(), increasing=Branch(), base_value=nothing)
    Mediator(kind, decreasing::Branch, increasing::Branch, base_value)

A signal that combines a decreasing and an increasing [`Branch`](@ref) around
a base value with the formula named `kind`; see [`mediateResponse`](@ref).
The three responses must satisfy
`decreasing.max_response ≤ base_value ≤ increasing.max_response`.

The mediator of a [`BehaviorRule`](@ref) may leave `base_value` as `nothing`:
the base is then the behavior's value for the cell type, which the simulator
supplies. A mediator used as an input of another signal needs a `base_value`.
"""
struct Mediator <: AbstractSignal
    kind::Symbol
    decreasing::Branch
    increasing::Branch
    base_value::Union{Nothing,Float64}
    function Mediator(kind::Union{Symbol,AbstractString}, decreasing::Branch, increasing::Branch, base_value::Union{Nothing,Real})
        isnothing(base_value) || isfinite(base_value) || throw(ArgumentError("A base value must be finite, got $base_value."))
        throwOnError(validateResponseLimits(decreasing.max_response, base_value, increasing.max_response))
        return new(_kind(canonicalMediator, mediators(), kind, "mediator"), decreasing, increasing, base_value)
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
"""
struct BehaviorRule
    behavior::String
    type::Symbol
    mediator::Mediator
    behavior_base::Union{Nothing,Float64}
    behavior_saturation::Union{Nothing,Float64}
    function BehaviorRule(behavior::AbstractString, type::Union{Symbol,AbstractString}, mediator::Mediator,
                          behavior_base::Union{Nothing,Real}, behavior_saturation::Union{Nothing,Real})
        isempty(strip(behavior)) && throw(ArgumentError("A rule must name its behavior."))
        type = _kind(canonicalBehaviorType, behaviorTypes(), type, "behavior type")
        throwOnError(validateBehaviorEndpoints(String(type), behavior_base, behavior_saturation))
        return new(behavior, type, mediator, behavior_base, behavior_saturation)
    end
end
BehaviorRule(behavior::AbstractString, mediator::Mediator; type::Union{Symbol,AbstractString}=first(behaviorTypes()),
             behavior_base::Union{Nothing,Real}=nothing, behavior_saturation::Union{Nothing,Real}=nothing) =
    BehaviorRule(behavior, type, mediator, behavior_base, behavior_saturation)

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
policy for dead cells, `:drop` or `:zero_response`, which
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
Base.:(==)(a::_Node, b::_Node) = typeof(a) === typeof(b) && all(getfield(a, i) == getfield(b, i) for i in 1:nfields(a))
Base.hash(a::_Node, h::UInt) = foldl((h, i) -> hash(getfield(a, i), h), 1:nfields(a); init=hash(typeof(a), h))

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
