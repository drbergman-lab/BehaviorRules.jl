#=
Sweeps of a rule over a grid: the value of the rule while one or two of its raw
signals vary and the others stay fixed, and the range over which each signal is
worth varying. The Plots recipe in ext/BehaviorRulesRecipesBaseExt.jl is built
on them. The HTML explorer has its own evaluator in JavaScript, since its page
runs without Julia.

Not exported.
=#

#=
A range to vary the raw signal of an elementary signal over when plotting:
from where the transformer is off to well past where it is on.
=#
function suggestSignalRange(e::_Elementary)
    s = e.signal
    if s isa Linear
        width = s.signal_max - s.signal_min
        return (s.signal_min - 0.2width, s.signal_max + 0.2width)
    elseif s isa Heaviside
        return (s.threshold - 1, s.threshold + 1)
    end
    reference = e.reference
    if s isa Union{PartialHill,Hill}
        isnothing(reference) && return (0.0, 3.0 * s.half_max)
        distance = s.half_max_distance
        return isIncreasing(reference) ? (reference.value, reference.value + 3 * distance) : (reference.value - 3 * distance, reference.value)
    end
    base = isnothing(reference) ? 0.0 : reference.value
    return (base, base + 1.0)
end

#=
Aggregate the suggested range across every elementary signal occurrence
sharing the name (the same name can appear on both the increasing and
decreasing branches with different transformer params — see the `tent`
and `vee` rulesets). The lower bound is clamped to 0 by default, since
most signals of a cell are non-negative; pass `signal_ranges=...` to
override on a per-signal basis.
=#
function _resolveRange(rule::BehaviorRule, name::AbstractString, override)
    if override isa Tuple{<:Real,<:Real}
        return (float(override[1]), float(override[2]))
    end
    matches = filter(e -> e.raw.name == name, elementarySignals(rule))
    isempty(matches) && throw(ArgumentError("signal '$name' is not referenced by behavior '$(rule.behavior)'"))
    lo = minimum(first(suggestSignalRange(s)) for s in matches)
    hi = maximum(last(suggestSignalRange(s))  for s in matches)
    return (max(0.0, float(lo)), float(hi))
end

function _resolveFixedValue(rule::BehaviorRule, name::AbstractString, override)
    override isa Real && return float(override)
    lo, hi = _resolveRange(rule, name, nothing)
    return 0.5 * (lo + hi)
end

function _baseSignals(rule::BehaviorRule,
                      varied::Tuple,
                      fixed::AbstractDict,
                      signal_ranges)
    signals = Dict{String,Float64}()
    range_dict = isnothing(signal_ranges) ? Dict{String,Tuple{Float64,Float64}}() : signal_ranges
    for name in rawSignalNames(rule)
        name in varied && continue
        override = get(fixed, name, nothing)
        signals[name] = _resolveFixedValue(rule, name, override)
    end
    return signals, range_dict
end

"""
    _sweep1D(rule; vary, fixed=Dict(), n=200, signal_ranges=nothing,
                       b_min=nothing, b_base=nothing, b_max=nothing)
        -> (xs::Vector{Float64}, ys::Vector{Float64})

Sweep `vary` (a raw signal name in `rule`) across its range (`signal_ranges[vary]`
or a range suggested by the transformers of that signal) at `n` points,
holding every other raw signal in `rule` at the value provided by `fixed`
(or the midpoint of its suggested range if absent). Returns the swept x
values and the corresponding `evaluateBehavior` outputs.
"""
function _sweep1D(rule::BehaviorRule;
                  vary::AbstractString,
                  fixed::AbstractDict = Dict{String,Float64}(),
                  n::Integer = 200,
                  signal_ranges = nothing,
                  b_min = nothing,
                  b_base = nothing,
                  b_max = nothing)
    base, range_dict = _baseSignals(rule, (vary,), fixed, signal_ranges)
    lo, hi = _resolveRange(rule, vary, get(range_dict, vary, nothing))
    xs = collect(range(lo, hi; length=n))
    ys = similar(xs)
    for (i, x) in pairs(xs)
        base[vary] = x
        ys[i] = evaluateBehavior(rule, base; b_min=b_min, b_base=b_base, b_max=b_max)
    end
    return xs, ys
end

"""
    _sweep2D(rule; vary, fixed=Dict(), n=50, signal_ranges=nothing,
                       b_min=nothing, b_base=nothing, b_max=nothing)
        -> (xs, ys, zs::Matrix{Float64})

Sweep two raw signal names (`vary = (xname, yname)`) across an n×n grid.
`zs[i, j]` is `evaluateBehavior(rule, …)` at `(xs[j], ys[i])` — row-major
in the y-axis, matching most plotting libraries' surface/heatmap convention.
"""
function _sweep2D(rule::BehaviorRule;
                  vary::Tuple{<:AbstractString,<:AbstractString},
                  fixed::AbstractDict = Dict{String,Float64}(),
                  n::Integer = 50,
                  signal_ranges = nothing,
                  b_min = nothing,
                  b_base = nothing,
                  b_max = nothing)
    xname, yname = vary
    xname == yname && throw(ArgumentError("vary tuple must reference two distinct signals; got ('$xname','$yname')"))
    base, range_dict = _baseSignals(rule, vary, fixed, signal_ranges)
    xlo, xhi = _resolveRange(rule, xname, get(range_dict, xname, nothing))
    ylo, yhi = _resolveRange(rule, yname, get(range_dict, yname, nothing))
    xs = collect(range(xlo, xhi; length=n))
    ys = collect(range(ylo, yhi; length=n))
    zs = Matrix{Float64}(undef, n, n)
    for (i, y) in pairs(ys), (j, x) in pairs(xs)
        base[xname] = x
        base[yname] = y
        zs[i, j] = evaluateBehavior(rule, base; b_min=b_min, b_base=b_base, b_max=b_max)
    end
    return xs, ys, zs
end
