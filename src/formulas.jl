using Statistics: mean, median, middle

export partialHillResponse, saturatingResponse, hillResponse
export linearResponse, inverseRange, heavisideResponse, referenceDifference
export aggregateResponse, mediateResponse

#=
The formulas of the rules grammar as functions of plain numbers. They do not
validate their parameters: see the validate*Parameters functions for that.
=#

"""
    partialHillResponse(signal::Real, half_max::Real, hill_power::Real)

Return `(signal / half_max)^hill_power`, the `partial_hill` transformer, for
`half_max ≥ 0` and `hill_power > 0`.

- A signal at or below zero gives `0`, even when `half_max` is zero.
- A positive signal with `half_max = 0` gives `Inf`.
- A `NaN` signal gives `NaN`.

# Examples
```jldoctest
julia> partialHillResponse(4.0, 2.0, 3)
8.0

julia> partialHillResponse(-4.0, 2.0, 3)
0.0
```
"""
@inline function partialHillResponse(signal::Real, half_max::Real, hill_power::Real)
    ratio = float(signal / half_max)
    ratio = signal <= 0 ? zero(ratio) : ratio #! also replaces the NaN of 0 / 0 when half_max = 0
    return ratio^hill_power
end

"""
    saturatingResponse(x::Real)

Return `x / (1 + x)` for `x ≥ 0`, with the limit `1` when `x` is infinite.
This maps a partial Hill response, or a sum of them, onto `[0, 1]`.
"""
@inline saturatingResponse(x::Real) = x == Inf ? one(float(x)) : x / (1 + x)

"""
    hillResponse(signal::Real, half_max::Real, hill_power::Real)

Return the `hill` transformer: [`saturatingResponse`](@ref) of
[`partialHillResponse`](@ref). The result is `0.5` at `half_max`, and `1` when
the partial Hill response is too large to represent.
"""
@inline hillResponse(signal::Real, half_max::Real, hill_power::Real) =
    saturatingResponse(partialHillResponse(signal, half_max, hill_power))

const Increasing = Val{:increasing}
const Decreasing = Val{:decreasing}

"""
    inverseRange(signal_min::Real, signal_max::Real)

Return `1 / (signal_max - signal_min)`, the factor a `linear` transformer
multiplies by. A program that evaluates the same signal many times can compute
it once and pass it to [`linearResponse`](@ref).
"""
@inline inverseRange(signal_min::Real, signal_max::Real) = inv(float(signal_max - signal_min))

"""
    linearResponse(signal::Real, signal_min::Real, signal_max::Real; increasing::Bool=true)
    linearResponse(direction::Val, signal::Real, signal_min::Real, signal_max::Real)
    linearResponse(direction::Val, signal::Real, signal_min::Real, signal_max::Real, inverse_range::Real)

Return the `linear` transformer for `signal_min < signal_max`: it goes from
`0` at `signal_min` to `1` at `signal_max` (from `1` to `0` if decreasing) and
is constant outside that range. The response is exactly `0` at the near end.
At the far end it is `1` or, for some ranges, one unit in the last place below
`1`, because the formula multiplies by the inverse of the range instead of
dividing by the range.

`direction` is `Val(:increasing)` or `Val(:decreasing)`, which selects the
formula at compile time. `inverse_range` is
[`inverseRange`](@ref)`(signal_min, signal_max)`. Every method gives the same
result: those without `inverse_range` compute it and call the one with it.

# Examples
```jldoctest
julia> linearResponse(12.5, 10.0, 20.0)
0.25

julia> linearResponse(Val(:decreasing), 12.5, 10.0, 20.0, inverseRange(10.0, 20.0))
0.75
```
"""
@inline function linearResponse(signal::Real, signal_min::Real, signal_max::Real; increasing::Bool=true)
    inverse_range = inverseRange(signal_min, signal_max)
    return increasing ? linearResponse(Val(:increasing), signal, signal_min, signal_max, inverse_range) :
                        linearResponse(Val(:decreasing), signal, signal_min, signal_max, inverse_range)
end
# The keyword methods pick a direction at run time; the Val methods hold the formulas.
# No branch on the signal: clamp compiles to selects, so a loop over signals stays fast.
@inline linearResponse(direction::Val, signal::Real, signal_min::Real, signal_max::Real) =
    linearResponse(direction, signal, signal_min, signal_max, inverseRange(signal_min, signal_max))
@inline linearResponse(::Increasing, signal::Real, signal_min::Real, signal_max::Real, inverse_range::Real) =
    clamp((signal - signal_min) * inverse_range, 0.0, 1.0)
@inline linearResponse(::Decreasing, signal::Real, signal_min::Real, signal_max::Real, inverse_range::Real) =
    clamp((signal_max - signal) * inverse_range, 0.0, 1.0)

"""
    heavisideResponse(signal::Real, threshold::Real; increasing::Bool=true)
    heavisideResponse(direction::Val, signal::Real, threshold::Real)

Return the `heaviside` transformer: `1` if `signal` is at or above `threshold`
(at or below it if decreasing), otherwise `0`. The response at the threshold
is `1` in both directions. A `NaN` signal gives `0`.

`direction` is `Val(:increasing)` or `Val(:decreasing)`, which selects the
formula at compile time.
"""
@inline heavisideResponse(signal::Real, threshold::Real; increasing::Bool=true) =
    (increasing ? signal >= threshold : signal <= threshold) ? 1.0 : 0.0
@inline heavisideResponse(::Increasing, signal::Real, threshold::Real) = signal >= threshold ? 1.0 : 0.0
@inline heavisideResponse(::Decreasing, signal::Real, threshold::Real) = signal <= threshold ? 1.0 : 0.0

"""
    referenceDifference(signal::Real, reference::Real; increasing::Bool=true)
    referenceDifference(direction::Val, signal::Real, reference::Real)

Return the distance of `signal` above `reference` (below it if decreasing), or
`0` if it is on the other side. This is what a signal measured from a
reference value passes to its transformer. A Hill half-max is measured from
the reference in the same way.

`direction` is `Val(:increasing)` or `Val(:decreasing)`, which selects the
formula at compile time.
"""
@inline referenceDifference(signal::Real, reference::Real; increasing::Bool=true) =
    max(increasing ? signal - reference : reference - signal, 0.0)
@inline referenceDifference(::Increasing, signal::Real, reference::Real) = max(signal - reference, 0.0)
@inline referenceDifference(::Decreasing, signal::Real, reference::Real) = max(reference - signal, 0.0)

"""
    aggregateResponse(aggregator, xs)

Combine the transformed signals `xs` (a vector or tuple) with the named
aggregator. No signals give `0`. `aggregator` is a name accepted by
[`canonicalAggregator`](@ref), or `Val(:name)` with a canonical name to select
the formula at compile time.

| Name                | Formula            |
|---------------------|--------------------|
| `multivariate_hill` | ∑xᵢ / (1 + ∑xᵢ)    |
| `sum`               | ∑xᵢ                |
| `product`           | ∏xᵢ                |
| `min`               | minᵢ xᵢ            |
| `max`               | maxᵢ xᵢ            |
| `mean`              | (1/n)∑xᵢ           |
| `median`            | median of xᵢ       |
| `geometric_mean`    | exp((1/n)∑log(xᵢ)) |
| `first`             | x₁                 |
| `custom`            | supplied by the simulator |

The result of `multivariate_hill` is clamped to `[0, 1]`, and an infinite sum
gives `1`. The values themselves are not clamped: a caller whose values can be
negative decides what to do with them before aggregating. `geometric_mean` is
`0` if a value is zero, and throws a `DomainError` if one is negative. The `custom`
aggregator throws an [`UnsupportedRuleError`](@ref).

# Examples
```jldoctest
julia> aggregateResponse("multivariate hill", (1.0, 2.0))
0.75

julia> aggregateResponse(Val(:sum), [1.0, 2.0])
3.0
```
"""
function aggregateResponse(aggregator::AbstractString, xs)
    canonical = canonicalAggregator(aggregator)
    isnothing(canonical) && throw(ArgumentError("Unknown aggregator '$aggregator'. Expected one of $(join(_AGGREGATORS, ", "))."))
    return aggregateResponse(Val(Symbol(canonical)), xs)
end
aggregateResponse(aggregator::Val, xs) = isempty(xs) ? 0.0 : _reduce(aggregator, xs)

_reduce(::Val{:multivariate_hill}, xs) = clamp(saturatingResponse(sum(xs)), 0.0, 1.0)
_reduce(::Val{:sum},               xs) = sum(xs)
_reduce(::Val{:product},           xs) = prod(xs)
_reduce(::Val{:min},               xs) = minimum(xs)
_reduce(::Val{:max},               xs) = maximum(xs)
_reduce(::Val{:mean},              xs) = mean(xs)
_reduce(::Val{:median},            xs) = median(xs)
_reduce(::Val{:median}, xs::NTuple{N,T}) where {N,T<:Real} = _tupleMedian(xs)
_reduce(::Val{:geometric_mean},    xs) = exp(sum(log, xs) / length(xs)) #! the product itself could overflow or underflow
_reduce(::Val{:first},             xs) = first(xs)
_reduce(::Val{:custom},            xs) = throw(UnsupportedRuleError("custom aggregator: its formula is supplied by the simulator and cannot be evaluated here"))

#=
The median of a tuple without sorting it, so without allocating: the k-th
smallest value is the one with fewer than k values below it and at least k
at or below it. Quadratic in the number of values, which is the number of
signals in one aggregator.
=#
function _tupleMedian(xs::NTuple{N,T}) where {N,T<:Real}
    any(isnan, xs) && return float(first(xs)) * NaN
    return middle(_kthSmallest(xs, (N + 1) ÷ 2), _kthSmallest(xs, N ÷ 2 + 1))
end

function _kthSmallest(xs::NTuple{N,T}, k::Int) where {N,T<:Real}
    kth = first(xs)
    for x in xs
        below = 0
        equal = 0
        for y in xs
            below += y < x
            equal += y == x
        end
        if below < k <= below + equal
            kth = x
            break
        end
    end
    return kth
end


"""
    mediateResponse(mediator, D::Real, U::Real, b_min::Real, b_base::Real, b_max::Real)

Combine the decreasing response `D` and the increasing response `U` with the
named mediator. `mediator` is a name accepted by [`canonicalMediator`](@ref),
or `Val(:name)` with a canonical name to select the formula at compile time.
`b_min` is the response when only the decreasing signals act, `b_base` the
response with no signals, and `b_max` the response when only the increasing
signals act. The `custom` mediator throws an [`UnsupportedRuleError`](@ref).

| Name                  | Formula                                              |
|-----------------------|------------------------------------------------------|
| `decreasing_dominant` | D·b_min + (1-D)·((1-U)·b_base + U·b_max)             |
| `increasing_dominant` | U·b_max + (1-U)·((1-D)·b_base + D·b_min)             |
| `neutral`             | b_base + D·(b_min - b_base) + U·(b_max - b_base)     |
| `custom`              | supplied by the simulator                            |

# Examples
```jldoctest
julia> mediateResponse("decreasing_dominant", 1.0, 1.0, 0.0, 1.0, 5.0)
0.0

julia> mediateResponse("neutral", 1.0, 1.0, 0.0, 1.0, 5.0)
4.0
```
"""
function mediateResponse(mediator::AbstractString, D::Real, U::Real, b_min::Real, b_base::Real, b_max::Real)
    canonical = canonicalMediator(mediator)
    isnothing(canonical) && throw(ArgumentError("Unknown mediator '$mediator'. Expected one of $(join(_MEDIATORS, ", "))."))
    return mediateResponse(Val(Symbol(canonical)), D, U, b_min, b_base, b_max)
end
mediateResponse(::Val{:decreasing_dominant}, D::Real, U::Real, b_min::Real, b_base::Real, b_max::Real) = D * b_min + (1 - D) * ((1 - U) * b_base + U * b_max)
mediateResponse(::Val{:increasing_dominant}, D::Real, U::Real, b_min::Real, b_base::Real, b_max::Real) = U * b_max + (1 - U) * ((1 - D) * b_base + D * b_min)
mediateResponse(::Val{:neutral},             D::Real, U::Real, b_min::Real, b_base::Real, b_max::Real) = b_base + D * (b_min - b_base) + U * (b_max - b_base)
mediateResponse(::Val{:custom},              D::Real, U::Real, b_min::Real, b_base::Real, b_max::Real) = throw(UnsupportedRuleError("custom mediator: its formula is supplied by the simulator and cannot be evaluated here"))
