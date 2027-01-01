# The rules

A rule gives one behavior of one kind of agent as a function of signals.

## Signals and transformers

A signal is a number the agent senses, such as a concentration or a pressure.
A transformer turns a signal `s` into a response.

| Type           | Parameters                      | Response                                   | Function                        |
|----------------|---------------------------------|--------------------------------------------|---------------------------------|
| `partial_hill` | `half_max` (γ), `hill_power` (n) | (s/γ)ⁿ                                     | [`partialHillResponse`](@ref)   |
| `hill`         | `half_max` (γ), `hill_power` (n) | x / (1 + x), where x = (s/γ)ⁿ              | [`hillResponse`](@ref)          |
| `linear`       | `signal_min`, `signal_max`      | from 0 at `signal_min` to 1 at `signal_max`, constant outside | [`linearResponse`](@ref) |
| `heaviside`    | `threshold`                     | 1 at or beyond `threshold`, otherwise 0    | [`heavisideResponse`](@ref)     |
| `identity`     | none                            | s                                          |                                 |

`linear` and `heaviside` have a direction, `increasing` (the default) or
`decreasing`. In the functions, give the direction as `Val(:increasing)`
or `Val(:decreasing)` to select the formula at compile time, or as the
`increasing` keyword. `step` and `switch` are other names for `heaviside`.

A `partial_hill`, `hill`, or `identity` signal can be measured from a
reference value instead of from zero. The transformer then acts on the
distance of the signal above the reference, or below it for a decreasing
reference, and a half-max is measured from the reference in the same way. See
[`referenceDifference`](@ref).

A transformer can also take the value of another signal, such as an
aggregator, in place of a raw signal, and a `constant` signal has a fixed
value. See [`Reference`](@ref), [`ConstantSignal`](@ref), and the other types
in [Rules as a tree](lib/tree.md).

## Aggregators

An aggregator combines the responses `xᵢ` of several signals into one number.
See [`aggregateResponse`](@ref).

| Name                | Formula            |
|---------------------|--------------------|
| `multivariate_hill` | ∑xᵢ / (1 + ∑xᵢ) (the default) |
| `sum`               | ∑xᵢ                |
| `product`           | ∏xᵢ                |
| `min`               | minᵢ xᵢ            |
| `max`               | maxᵢ xᵢ            |
| `mean`              | (1/n)∑xᵢ           |
| `median`            | median of xᵢ       |
| `geometric_mean`    | (∏xᵢ)^(1/n), computed as exp((1/n)∑log(xᵢ)) |
| `first`             | x₁                 |
| `custom`            | your own function; see [Custom aggregators and mediators](@ref) |

## Mediators

A rule has two aggregators: `D` combines the signals that decrease the
behavior and `U` those that increase it. A mediator combines `D` and `U` with
three response limits: `b₋`, the response when only the decreasing signals
act; `b₀`, the response with no signals; and `b₊`, the response when only the
increasing signals act, with `b₋ ≤ b₀ ≤ b₊`. See [`mediateResponse`](@ref).

| Name                  | Formula                                     |
|-----------------------|---------------------------------------------|
| `decreasing_dominant` | D·b₋ + (1−D)·((1−U)·b₀ + U·b₊) (the default) |
| `increasing_dominant` | U·b₊ + (1−U)·((1−D)·b₀ + D·b₋)              |
| `neutral`             | b₀ + D·(b₋ − b₀) + U·(b₊ − b₀)              |
| `custom`              | your own function; see [Custom aggregators and mediators](@ref) |

## Behavior types

| Type          | Meaning of the mediator's result |
|---------------|----------------------------------|
| `setter` (the default) | the value of the behavior |
| `accumulator` | the rate of change of the behavior: a positive rate moves it toward a saturation value at or above its base, a negative rate back toward the base |
| `attenuator`  | as `accumulator`, with a saturation value at or below the base |

Over a time `dt`, an accumulator or attenuator takes the behavior from `y` to
`e + (y − e)·exp(−|r|·dt)`, where `r` is the rate and `e` is the saturation
value if `r` is positive and the base if it is negative. See
[`advanceRule`](@ref).

## Names

Every name is matched without regard to case, spaces, underscores, or
hyphens, so `partial_hill`, `Partial Hill`, and `PartialHill` are the same.
The `canonical*` functions in [Names](lib/names.md) return the canonical
spelling.
