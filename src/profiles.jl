export RuleProfile, FULL_PROFILE, PHYSICELL_PROFILE, validateRules

"""
    RuleProfile(; name, signal_types, aggregators, mediators, behavior_types, references,
                composition, nesting, dead_cells, signal_name, behavior_name)

The part of the rules standard that one program accepts, for
[`validateRules`](@ref). Every keyword defaults to the whole standard.

- `name`: what to call the profile in a message.
- `signal_types`: the allowed elementary types and `"constant"`.
- `aggregators`, `mediators`, `behavior_types`, `dead_cells`: the allowed names.
  Leave `"custom"` out to refuse custom formulas.
- `references`: whether a [`Reference`](@ref) is allowed.
- `composition`: whether a transformer may take another signal as its input.
  A transformer of a reference to a raw signal is not composition.
- `nesting`: whether an aggregator or mediator may be an input of another signal.
- `signal_name`, `behavior_name`: functions that say whether the program knows
  a raw signal or a behavior by that name.

See [`FULL_PROFILE`](@ref) and [`PHYSICELL_PROFILE`](@ref).
"""
Base.@kwdef struct RuleProfile
    name::String = "full"
    signal_types::Vector{String} = [_ELEMENTARY_TYPES..., _CONSTANT_TYPES...]
    aggregators::Vector{String} = collect(_AGGREGATORS)
    mediators::Vector{String} = collect(_MEDIATORS)
    behavior_types::Vector{String} = collect(_BEHAVIOR_TYPES)
    references::Bool = true
    composition::Bool = true
    nesting::Bool = true
    dead_cells::Vector{String} = collect(_DEAD_CELL_POLICIES)
    signal_name::Function = Returns(true)
    behavior_name::Function = Returns(true)
end

"""
    FULL_PROFILE

The [`RuleProfile`](@ref) that accepts the whole standard.
"""
const FULL_PROFILE = RuleProfile()

"""
    PHYSICELL_PROFILE

The [`RuleProfile`](@ref) of rules that PhysiCell reads: no constant signals,
no transformer of another signal, and the `zero_response` policy for dead
cells.
"""
const PHYSICELL_PROFILE = RuleProfile(; name="PhysiCell", signal_types=collect(_ELEMENTARY_TYPES), composition=false,
                                      dead_cells=["zero_response"])

"""
    validateRules(rules::Rules; profile::RuleProfile=FULL_PROFILE) -> Vector{ValidationIssue}
    validateRules(rule::BehaviorRule; profile=FULL_PROFILE, location="")

Check rules beyond what their constructors check, and against `profile`.

Errors: anything outside the profile (`kind` `:unsupported`), a cell type or a
behavior that appears twice, and a mediator used as an input without a
`base_value`.

Warnings: a rule with no signals, which holds its base value, an aggregator
with no signals used as an input, which counts as `0`, and an
accumulator or attenuator whose rates look unintended, such as no
`behavior_saturation` or a positive base rate.

Use [`throwOnError`](@ref) to turn the errors into an exception.
"""
function validateRules(rules::Rules; profile::RuleProfile=FULL_PROFILE)
    issues = ValidationIssue[]
    String(rules.dead_cells) in profile.dead_cells ||
        push!(issues, _unsupported(profile, "", "the dead-cell policy '$(rules.dead_cells)'"))
    cell_types = String[]
    for ruleset in rules.rulesets
        location = "cell type '$(ruleset.cell_type)'"
        ruleset.cell_type in cell_types && push!(issues, ValidationIssue(:error, location, "more than one ruleset for this cell type"))
        push!(cell_types, ruleset.cell_type)
        behaviors = String[]
        for rule in ruleset.rules
            rule_location = "behavior '$(rule.behavior)' of $location"
            rule.behavior in behaviors && push!(issues, ValidationIssue(:error, rule_location, "more than one rule for this behavior"))
            push!(behaviors, rule.behavior)
            append!(issues, validateRules(rule; profile=profile, location=rule_location))
        end
    end
    return issues
end

function validateRules(rule::BehaviorRule; profile::RuleProfile=FULL_PROFILE, location::AbstractString="")
    issues = ValidationIssue[]
    profile.behavior_name(rule.behavior)::Bool || push!(issues, _unsupported(profile, location, "the behavior '$(rule.behavior)'"))
    String(ruleType(rule)) in profile.behavior_types || push!(issues, _unsupported(profile, location, "the behavior type '$(ruleType(rule))'"))
    mediator = rule.mediator
    _hasInputs(mediator) || push!(issues, ValidationIssue(:warning, location, "no signals, so the behavior holds its base value", :no_signals))
    ruleType(rule) === :setter || _rateWarnings!(issues, rule, location)
    _checkMediator!(issues, mediator, profile, location)
    return issues
end

_unsupported(profile::RuleProfile, location::AbstractString, what::AbstractString) =
    ValidationIssue(:error, location, "$what is not supported by the $(profile.name) profile", :unsupported)

function _rateWarnings!(issues, rule::BehaviorRule, location)
    warn(message) = push!(issues, ValidationIssue(:warning, location, "$(ruleType(rule)) $message", :unusual))
    mediator = rule.mediator
    isnothing(rule.behavior_saturation) && warn("has no behavior_saturation, so nothing bounds the behavior")
    if isnothing(mediator.base_value)
        warn("has no base_value, so the behavior does not relax when there are no signals")
    elseif mediator.base_value > 0
        warn("has a positive base_value ($(mediator.base_value)); the base rate is usually ≤ 0 so that the behavior relaxes toward its base")
    end
    for (branch, side, wrong) in ((mediator.decreasing, "decreasing", >(0)), (mediator.increasing, "increasing", <(0)))
        isempty(branch.aggregator.inputs) || isnothing(branch.max_response) || !wrong(branch.max_response) ||
            warn("has a $(side == "decreasing" ? "positive" : "negative") $side max_response ($(branch.max_response))")
    end
    return issues
end

function _checkMediator!(issues, mediator::Mediator, profile::RuleProfile, location)
    String(mediatorType(mediator)) in profile.mediators || push!(issues, _unsupported(profile, location, "the mediator '$(mediatorType(mediator))'"))
    for branch in (mediator.decreasing, mediator.increasing)
        _checkAggregator!(issues, branch.aggregator, profile, location)
    end
    return issues
end

function _checkAggregator!(issues, aggregator::Aggregator, profile::RuleProfile, location)
    #! the aggregator of a side with no signals is never used
    isempty(aggregator.inputs) || String(aggregatorType(aggregator)) in profile.aggregators ||
        push!(issues, _unsupported(profile, location, "the aggregator '$(aggregatorType(aggregator))'"))
    for input in aggregator.inputs
        _checkSignal!(issues, input, profile, location)
    end
    return issues
end

# A signal that is an input of another signal.
function _checkSignal!(issues, s::Mediator, profile::RuleProfile, location)
    profile.nesting || push!(issues, _unsupported(profile, location, "a mediator as an input"))
    isnothing(s.base_value) && push!(issues, ValidationIssue(:error, location, "a mediator used as an input must have a base_value", :missing))
    return _checkMediator!(issues, s, profile, location)
end

function _checkSignal!(issues, s::Aggregator, profile::RuleProfile, location)
    profile.nesting || push!(issues, _unsupported(profile, location, "an aggregator as an input"))
    isempty(s.inputs) && push!(issues, ValidationIssue(:warning, location, "an aggregator with no signals is an input and counts as 0", :no_signals))
    return _checkAggregator!(issues, s, profile, location)
end

function _checkSignal!(issues, s::RawSignal, profile::RuleProfile, location)
    "identity" in profile.signal_types || push!(issues, _unsupported(profile, location, "the signal type 'identity'"))
    return _checkName!(issues, s, profile, location)
end

function _checkName!(issues, s::RawSignal, profile::RuleProfile, location)
    profile.signal_name(s.name)::Bool || push!(issues, _unsupported(profile, location, "the signal '$(s.name)'"))
    return issues
end

function _checkSignal!(issues, s::ConstantSignal, profile::RuleProfile, location)
    "constant" in profile.signal_types || push!(issues, _unsupported(profile, location, "a constant signal"))
    return issues
end

function _checkSignal!(issues, s::Union{Reference,PartialHill,Hill,Linear,Heaviside}, profile::RuleProfile, location)
    type = _signalType(s)
    type in profile.signal_types || push!(issues, _unsupported(profile, location, "the signal type '$type'"))
    input = s.input
    if s isa Reference
        profile.references || push!(issues, _unsupported(profile, location, "a reference"))
    elseif input isa Reference && s isa Union{PartialHill,Hill}
        #! a transformer of a reference is the <reference> of a signal, not composition
        profile.references || push!(issues, _unsupported(profile, location, "a reference"))
        input = input.input
    end
    if input isa RawSignal
        _checkName!(issues, input, profile, location)
    else
        profile.composition || push!(issues, _unsupported(profile, location, "a $type of another signal"))
        _checkSignal!(issues, input, profile, location)
    end
    return issues
end
