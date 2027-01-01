export AbstractSignal, RawSignal, ConstantSignal, Reference
export PartialHill, Hill, Linear, Heaviside
export Aggregator, Branch, Mediator

#=
The signals: everything in a rule that produces a number from the state of a
cell. This file is only the types, each with the constructor that checks its
arguments. A rule is a tree of them:

    BehaviorRule "cycle entry"            (rules.jl)
    └─ Mediator                           combines two sides around a base value
       ├─ decreasing: Branch              an aggregator, and the response that side reaches
       │  └─ Aggregator                   reduces its inputs to one number
       │     └─ Hill                      a transformer: one input, one response
       │        └─ RawSignal "pressure"   a leaf: read from the simulator by name
       └─ increasing: Branch
          └─ Aggregator
             ├─ Linear
             │  └─ RawSignal "oxygen"
             └─ ConstantSignal            a leaf: a fixed number

which is written

    BehaviorRule("cycle entry", Mediator(;
        decreasing=Branch([Hill("pressure", 0.5, 4)], 0.0),
        increasing=Branch([Linear("oxygen", 5, 38), ConstantSignal(0.1)], 0.003)))

There are three groups, in this order below:

1. leaves:        RawSignal, ConstantSignal
2. transformers:  Reference, PartialHill, Hill, Linear, Heaviside (one input each)
3. combinations:  Aggregator (any number of inputs), Mediator (two Branches)

Type parameters. A struct here has a type parameter for each thing that
decides which formula runs, in place of a field:

    Linear{D,I}        D is :increasing or :decreasing; I is the type of its input
    Aggregator{K,F,T}  K is the kind, such as :sum; T is the tuple type of its inputs
    Mediator{K,F,D,U}  K is the kind; D and U are the types of its two branches

(`F` is the type of the function of a `custom` aggregator or mediator, and is
`Nothing` otherwise.) The constructor sets them from ordinary arguments, so
`Linear("oxygen", 5, 38; increasing=false)` is a `Linear{:decreasing,...}`.
Because the inputs are parameters too, a whole rule is one concrete type, and
evaluate.jl compiles to straight-line code for it with no decisions left to
make for each cell. To read a parameter back, use `isIncreasing(signal)`,
`aggregatorType(aggregator)`, `mediatorType(mediator)`, and `ruleType(rule)`;
they are in tree_support.jl, which also holds the small helpers the
constructors call.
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

# ── 1. Leaves ────────────────────────────────────────────────────────────────

"""
    RawSignal(name::AbstractString, applies_to_dead::Bool=false)

A signal read from the simulator by `name`, such as `"oxygen"`. The name is
not interpreted here. `applies_to_dead` says whether it is a signal of a dead
cell too; see [`deadCellRule`](@ref).

Used directly as an input, a raw signal is the `identity` transformer.

The one kind of name that is not accepted is `"grad(oxygen)"`, for any
substrate, which PhysiCell allows. Write `"oxygen gradient"` instead.

The field `reader` is the simulator's function for reading the signal, which
[`bindRule`](@ref) sets; it is `nothing` in a rule as read from a file.
"""
struct RawSignal{F} <: AbstractSignal
    name::String
    applies_to_dead::Bool
    reader::F
    function RawSignal(name::AbstractString, applies_to_dead::Bool=false, reader=nothing)
        isempty(strip(name)) && throw(ArgumentError("A raw signal must have a name."))
        _checkSignalName(name)
        return new{typeof(reader)}(name, applies_to_dead, reader)
    end
end

"""
    ConstantSignal(value::Real, applies_to_dead::Bool=false)

A signal with a fixed, finite value, which costs nothing to read.
`applies_to_dead` says whether it is a signal of a dead cell too, as for a
[`RawSignal`](@ref); see [`deadCellRule`](@ref).
"""
struct ConstantSignal <: AbstractSignal
    value::Float64
    applies_to_dead::Bool
    function ConstantSignal(value::Real, applies_to_dead::Bool=false)
        isfinite(value) || throw(ArgumentError("A constant signal must be finite, got $value."))
        return new(value, applies_to_dead)
    end
end

# ── 2. Transformers: one input, one response ─────────────────────────────────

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
    function Reference(input::AbstractSignal, value::Real, increasing::Bool)
        isfinite(value) || throw(ArgumentError("A reference value must be finite, got $value."))
        return new{_directionSymbol(increasing),typeof(input)}(input, value)
    end
end
Reference(input, value::Real; increasing::Bool=true) = Reference(_signal(input), value, increasing)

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
    function PartialHill(input::AbstractSignal, half_max::Real, hill_power::Real)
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
    function Hill(input::AbstractSignal, half_max::Real, hill_power::Real)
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
    function Linear(input::AbstractSignal, signal_min::Real, signal_max::Real, increasing::Bool)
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
    function Heaviside(input::AbstractSignal, threshold::Real, increasing::Bool)
        throwOnError(validateHeavisideParameters(threshold))
        return new{_directionSymbol(increasing),typeof(input)}(input, threshold)
    end
end
Heaviside(input, threshold::Real; increasing::Bool=true) = Heaviside(_signal(input), threshold, increasing)

# ── 3. Combinations ──────────────────────────────────────────────────────────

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
    function Aggregator(kind::Union{Symbol,AbstractString}, inputs::Tuple, custom=nothing)
        kind = _kind(canonicalAggregator, aggregators(), kind, "aggregator")
        _checkCustom(kind, custom, "aggregator")
        inputs = _signals(inputs)
        return new{kind,typeof(custom),typeof(inputs)}(inputs, custom)
    end
end
Aggregator(kind::Union{Symbol,AbstractString}, inputs::AbstractVector, custom=nothing) = Aggregator(kind, _signals(inputs), custom)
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
    function Branch(aggregator::Aggregator, max_response::Union{Nothing,Real}=nothing)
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
    function Mediator(kind::Union{Symbol,AbstractString}, decreasing::Branch, increasing::Branch,
                      base_value::Union{Nothing,Real}, custom=nothing)
        isnothing(base_value) || isfinite(base_value) || throw(ArgumentError("A base value must be finite, got $base_value."))
        throwOnError(validateResponseLimits(decreasing.max_response, base_value, increasing.max_response))
        kind = _kind(canonicalMediator, mediators(), kind, "mediator")
        _checkCustom(kind, custom, "mediator")
        return new{kind,typeof(custom),typeof(decreasing),typeof(increasing)}(decreasing, increasing, base_value, custom)
    end
end
Mediator(; kind::Union{Symbol,AbstractString}=first(mediators()), decreasing::Branch=Branch(), increasing::Branch=Branch(),
         base_value::Union{Nothing,Real}=nothing) = Mediator(kind, decreasing, increasing, base_value)
