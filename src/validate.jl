export ValidationIssue, ValidationReport
export validateElements, validateHillParameters, validateLinearParameters, validateHeavisideParameters
export validateResponseLimits, validateBehaviorEndpoints, throwOnError

"""
    ValidationIssue(severity::Symbol, where::String, message::String, kind::Symbol=:invalid)

A single finding from one of the checks, such as [`validateHillParameters`](@ref).
`severity` is `:error` (the rule is not valid) or `:warning` (likely benign, but
the rule may not behave as intended). `where` says which rule or signal the
finding is about.

`kind` says what was found, so that a program can treat one kind differently
from the severity it was reported with:

| `kind`          | Finding                                                    |
|-----------------|------------------------------------------------------------|
| `:invalid`      | a value that is not allowed                                |
| `:missing`      | a required element is absent                               |
| `:unrecognized` | an element whose name is not part of the grammar           |
| `:no_signals`   | a behavior or mediator with neither branch of signals      |
| `:no_effect`    | an element that is recognized but does nothing where it is |
| `:unsupported`  | a feature outside the [`RuleProfile`](@ref) checked against |
| `:unusual`      | a valid rule that is unlikely to be what was meant         |
"""
struct ValidationIssue
    severity::Symbol
    where::String
    message::String
    kind::Symbol
end
ValidationIssue(severity::Symbol, where::AbstractString, message::AbstractString) = ValidationIssue(severity, where, message, :invalid)

"""
    ValidationReport(path::String, issues::Vector{ValidationIssue})

The findings for one rules file, as returned by [`validateRulesFile`](@ref).
`isvalid(report)` is `true` if no issue is an error, and `isempty(report)` if
there are no issues at all. Showing a report lists the issues.
"""
struct ValidationReport
    path::String
    issues::Vector{ValidationIssue}
end

Base.isempty(r::ValidationReport) = isempty(r.issues)
Base.isvalid(r::ValidationReport) = !any(i -> i.severity == :error, r.issues)

function Base.show(io::IO, ::MIME"text/plain", r::ValidationReport)
    println(io, "ValidationReport for $(r.path)")
    if isempty(r.issues)
        print(io, "  ✓ no issues found")
        return
    end
    nerrors = count(i -> i.severity == :error, r.issues)
    print(io, "  $nerrors error(s), $(length(r.issues) - nerrors) warning(s)")
    for issue in r.issues
        tag = issue.severity == :error ? "ERROR" : "WARN "
        print(io, "\n  [$tag] ", isempty(issue.where) ? "" : "$(issue.where): ", issue.message)
    end
end
Base.show(io::IO, r::ValidationReport) = show(io, MIME("text/plain"), r)

"""
    validateElements(kind::AbstractString, names; location::AbstractString="",
                     unrecognized::Symbol=:warning, no_signals::Symbol=:warning) -> Vector{ValidationIssue}

Check the names of the child elements of one element against
[`elementNames`](@ref)`(kind)`. A missing required element is an error. A
`<type>` in a `partial_hill`, `hill`, or `identity` signal is a warning because
it has no effect.

Two findings are warnings by default and become errors on request:

- `unrecognized`: the severity of a name that is not part of the grammar.
- `no_signals`: the severity of a behavior or mediator with neither
  `<decreasing_signals>` nor `<increasing_signals>`. Such a rule responds to
  nothing and holds its base value.

Each is `:warning` or `:error`. The `kind` field of each
[`ValidationIssue`](@ref) says which finding it is.

`names` is any collection of strings. As in every check,
`location` says where the values are from and becomes the `where` field of the
issues.

# Examples
```jldoctest
julia> issues = validateElements("heaviside", ["treshold", "applies_to_dead"]);

julia> foreach(issue -> println(issue.severity, " (", issue.kind, "): ", issue.message), issues)
warning (unrecognized): unrecognized element <treshold> in a heaviside signal; expected one of threshold, applies_to_dead, type, signal
error (missing): missing required <threshold> in a heaviside signal

julia> only(validateElements("behavior", ["base_value"]; no_signals=:error)).severity
:error
```
"""
function validateElements(kind::AbstractString, names; location::AbstractString="",
                          unrecognized::Symbol=:warning, no_signals::Symbol=:warning)
    for severity in (unrecognized, no_signals)
        severity in (:warning, :error) || throw(ArgumentError("A severity must be :warning or :error, got :$severity."))
    end
    issues = ValidationIssue[]
    names = unique(names)
    required, optional = elementNames(kind)
    type = canonicalSignalType(kind)
    parent = isnothing(type) ? "<$kind>" : "a $type signal"
    for child in names
        (child in required || child in optional) && continue
        if child == "type" && type in ("partial_hill", "hill", "identity")
            push!(issues, ValidationIssue(:warning, location, "<type> has no effect in $parent", :no_effect))
        else
            push!(issues, ValidationIssue(unrecognized, location, "unrecognized element <$child> in $parent; expected one of $(join((required..., optional...), ", "))", :unrecognized))
        end
    end
    for child in required
        child in names || push!(issues, ValidationIssue(:error, location, "missing required <$child> in $parent", :missing))
    end
    if (kind == "behavior" || type == "mediator") && !any(in(names), _BRANCHES)
        push!(issues, ValidationIssue(no_signals, location, "neither <decreasing_signals> nor <increasing_signals> in $parent, which then holds its base value", :no_signals))
    end
    return issues
end

"""
    validateHillParameters(half_max::Real, hill_power::Real; reference::Union{Nothing,Real}=nothing,
                           increasing::Bool=true, location::AbstractString="") -> Vector{ValidationIssue}

Check the parameters of a `partial_hill` or `hill` signal. `hill_power` must be
positive and finite. `half_max` must be positive and finite when measured from
zero or, if there is a `reference` value, from the reference in its direction:
above an `increasing` reference and below a decreasing one.
"""
function validateHillParameters(half_max::Real, hill_power::Real; reference::Union{Nothing,Real}=nothing,
                                increasing::Bool=true, location::AbstractString="")
    issues = ValidationIssue[]
    if isnothing(reference)
        _isPositiveFinite(half_max) || push!(issues, ValidationIssue(:error, location, "<half_max> must be positive and finite, got $half_max"))
    elseif !_isPositiveFinite(referenceDifference(half_max, reference; increasing=increasing))
        side = increasing ? "above an increasing" : "below a decreasing"
        push!(issues, ValidationIssue(:error, location, "<half_max> must be $side reference and finite, got half_max=$half_max and reference=$reference"))
    end
    _isPositiveFinite(hill_power) || push!(issues, ValidationIssue(:error, location, "<hill_power> must be positive and finite, got $hill_power"))
    return issues
end

_isPositiveFinite(x::Real) = x > 0 && isfinite(x)

"""
    validateLinearParameters(signal_min::Real, signal_max::Real; location::AbstractString="") -> Vector{ValidationIssue}

Check the parameters of a `linear` signal: both are finite, `signal_min` is
less than `signal_max`, and [`inverseRange`](@ref) of them is finite and
positive, which fails only when the two are too close together or too far
apart to represent.
"""
function validateLinearParameters(signal_min::Real, signal_max::Real; location::AbstractString="")
    if !(isfinite(signal_min) && isfinite(signal_max) && signal_min < signal_max)
        return [ValidationIssue(:error, location, "<signal_min> must be less than <signal_max> and both must be finite, got signal_min=$signal_min and signal_max=$signal_max")]
    end
    _isPositiveFinite(inverseRange(signal_min, signal_max)) && return ValidationIssue[]
    return [ValidationIssue(:error, location, "the range from <signal_min> to <signal_max> is too small or too large to represent, got signal_min=$signal_min and signal_max=$signal_max")]
end

"""
    validateHeavisideParameters(threshold::Real; location::AbstractString="") -> Vector{ValidationIssue}

Check the parameter of a `heaviside` signal: `threshold` is finite.
"""
function validateHeavisideParameters(threshold::Real; location::AbstractString="")
    isfinite(threshold) && return ValidationIssue[]
    return [ValidationIssue(:error, location, "<threshold> must be finite, got $threshold")]
end

"""
    validateResponseLimits(b_min, b_base, b_max; location::AbstractString="") -> Vector{ValidationIssue}

Check that `b_min ≤ b_base ≤ b_max`, where `b_min` is the `<max_response>` of
the decreasing signals, `b_base` is the `<base_value>`, and `b_max` is the
`<max_response>` of the increasing signals. A value that is `nothing` is
omitted from the comparison.
"""
function validateResponseLimits(b_min::Union{Nothing,Real}, b_base::Union{Nothing,Real}, b_max::Union{Nothing,Real}; location::AbstractString="")
    limits = filter(!isnothing, [b_min, b_base, b_max])
    any(isnan, limits) || !issorted(limits) || return ValidationIssue[]
    return [ValidationIssue(:error, location, "must have decreasing <max_response> ≤ <base_value> ≤ increasing <max_response>, got $(join((something(b, "none") for b in (b_min, b_base, b_max)), ", "))")]
end

"""
    validateBehaviorEndpoints(type::AbstractString, behavior_base, behavior_saturation;
                              location::AbstractString="") -> Vector{ValidationIssue}

Check `<behavior_base>` and `<behavior_saturation>` against the behavior
`type`. The saturation of an `"accumulator"` must be at or above the base and
that of an `"attenuator"` at or below it. A `"setter"` has neither. Pass
`nothing` for a value that is not known; then the two are not compared. Throw
an `ArgumentError` if `type` is not a behavior type.
"""
function validateBehaviorEndpoints(type::AbstractString, behavior_base::Union{Nothing,Real}, behavior_saturation::Union{Nothing,Real}; location::AbstractString="")
    canonical = canonicalBehaviorType(type)
    isnothing(canonical) && throw(ArgumentError("Unknown behavior type '$type'. Expected one of $(join(_BEHAVIOR_TYPES, ", "))."))
    if canonical == "setter"
        isnothing(behavior_base) && isnothing(behavior_saturation) && return ValidationIssue[]
        return [ValidationIssue(:error, location, "<behavior_base> and <behavior_saturation> are only meaningful for an accumulator or attenuator, not a setter")]
    end
    (isnothing(behavior_base) || isnothing(behavior_saturation)) && return ValidationIssue[]
    is_accumulator = canonical == "accumulator"
    valid = is_accumulator ? behavior_saturation >= behavior_base : behavior_saturation <= behavior_base
    valid && return ValidationIssue[]
    side = is_accumulator ? "at or above" : "at or below"
    return [ValidationIssue(:error, location, "$canonical must have <behavior_saturation> $side the behavior base, got saturation=$behavior_saturation and base=$behavior_base")]
end

"""
    throwOnError(issues::AbstractVector{ValidationIssue})

Throw an `ArgumentError` listing every issue with severity `:error`. Return
`nothing` if there are none; warnings are ignored.

# Examples
```jldoctest
julia> throwOnError(validateHillParameters(0.5, 2))

julia> throwOnError(validateHillParameters(0.5, -2; location="signal 'oxygen'"))
ERROR: ArgumentError: signal 'oxygen': <hill_power> must be positive and finite, got -2
[...]
```
"""
function throwOnError(issues::AbstractVector{ValidationIssue})
    errors = filter(i -> i.severity == :error, issues)
    isempty(errors) && return nothing
    throw(ArgumentError(join((isempty(i.where) ? i.message : "$(i.where): $(i.message)" for i in errors), "\n")))
end
