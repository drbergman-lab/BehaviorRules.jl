using LightXML

export FORMAT_VERSION, readRules, writeRules, validateRulesFile

"""
    FORMAT_VERSION

The version of the rules file format that [`writeRules`](@ref) writes, as the
`version` attribute of the root element. It is separate from the version of
this package: a later minor version adds to the format, and a later major
version changes the meaning of something in it.
"""
const FORMAT_VERSION = v"1.0"

const _HAS_REFERENCE = ("partial_hill", "hill", "identity")

# ─────────────────────────────────────────────────────────────────────────────
# Reading
# ─────────────────────────────────────────────────────────────────────────────

# What the reader collects and how severe the two adjustable findings are.
struct _Reader
    issues::Vector{ValidationIssue}
    unrecognized::Symbol
    no_signals::Symbol
    function _Reader(unrecognized::Symbol, no_signals::Symbol)
        for severity in (unrecognized, no_signals)
            severity in (:warning, :error) || throw(ArgumentError("A severity must be :warning or :error, got :$severity."))
        end
        return new(ValidationIssue[], unrecognized, no_signals)
    end
end

# Thrown to abandon a rule whose problem is already among the issues.
struct _Reported <: Exception end

_issue!(r::_Reader, severity::Symbol, location, message, kind::Symbol=:invalid) =
    push!(r.issues, ValidationIssue(severity, location, message, kind))

"""
    readRules(path::AbstractString; unrecognized=:warning, no_signals=:warning, default_dead_cells=:drop) -> Rules
    readRules(root::LightXML.XMLElement; kwargs...) -> Rules

Read a rules file, or a `<behavior_rulesets>` element that is already parsed,
into [`Rules`](@ref). The format is described on the file format page of the
documentation.

Every error in the file is collected and thrown as one `ArgumentError`.
Warnings are logged. Two findings are warnings by default and errors on
request, as in [`validateElements`](@ref):

- `unrecognized`: an element that is not part of the format. It is skipped.
- `no_signals`: a behavior or mediator with no signals, which holds its base
  value, or an aggregator with no signals used as an input, which is left out.

`default_dead_cells` is the policy of a file that has no `dead_cells`
attribute. To get the findings as a report instead of an exception, use
[`validateRulesFile`](@ref).
"""
function readRules(path::AbstractString; kwargs...)
    isfile(path) || throw(ArgumentError("Rules file not found: $path"))
    doc = parse_file(path)
    try
        return readRules(root(doc); kwargs...)
    finally
        free(doc)
    end
end

function readRules(xml_root::XMLElement; unrecognized::Symbol=:warning, no_signals::Symbol=:warning,
                   default_dead_cells::Union{Symbol,AbstractString}=first(deadCellPolicies()))
    reader = _Reader(unrecognized, no_signals)
    rules = _readRoot(reader, xml_root, default_dead_cells)
    throwOnError(reader.issues)
    for issue in reader.issues
        @warn (isempty(issue.where) ? issue.message : "$(issue.where): $(issue.message)")
    end
    return rules::Rules
end

"""
    validateRulesFile(path::AbstractString; profile::RuleProfile=FULL_PROFILE, unrecognized=:warning,
                      no_signals=:warning, default_dead_cells=:drop) -> ValidationReport

Read a rules file as [`readRules`](@ref) does and return every finding in a
[`ValidationReport`](@ref) instead of throwing or logging: the problems in the
file, then those of [`validateRules`](@ref) with `profile` for the rules that
could be read. One bad rule does not stop the others from being checked.

```julia
report = validateRulesFile("rules.xml")
isvalid(report) || error("The rules file has problems:\\n\$report")
```
"""
function validateRulesFile(path::AbstractString; profile::RuleProfile=FULL_PROFILE, unrecognized::Symbol=:warning,
                           no_signals::Symbol=:warning, default_dead_cells::Union{Symbol,AbstractString}=first(deadCellPolicies()))
    reader = _Reader(unrecognized, no_signals)
    if !isfile(path)
        _issue!(reader, :error, "", "file not found: $path")
        return ValidationReport(path, reader.issues)
    end
    doc = try
        parse_file(path)
    catch err
        _issue!(reader, :error, "", "could not parse as XML: $(sprint(showerror, err))")
        return ValidationReport(path, reader.issues)
    end
    rules = try
        _readRoot(reader, root(doc), default_dead_cells)
    finally
        free(doc)
    end
    issues = reader.issues
    #! the reader has already reported a rule with no signals, at the severity asked for
    isnothing(rules) || append!(issues, filter(i -> i.kind != :no_signals, validateRules(rules; profile=profile)))
    return ValidationReport(path, issues)
end

function _readRoot(r::_Reader, xml_root::XMLElement, default_dead_cells)
    if name(xml_root) != "behavior_rulesets"
        _issue!(r, :error, "", "the root element must be <behavior_rulesets>, got <$(name(xml_root))>")
        return nothing
    end
    _readVersion!(r, xml_root)
    dead_cells = something(attribute(xml_root, "dead_cells"), String(default_dead_cells))
    if isnothing(canonicalDeadCellPolicy(dead_cells))
        _issue!(r, :error, "", "unknown dead_cells=\"$dead_cells\"; expected one of $(join(deadCellPolicies(), ", "))")
        dead_cells = first(deadCellPolicies())
    end
    rulesets = BehaviorRuleset[]
    for e in child_elements(xml_root)
        if name(e) == "behavior_ruleset"
            ruleset = _readRuleset(r, e)
            isnothing(ruleset) || push!(rulesets, ruleset)
        else
            _issue!(r, r.unrecognized, "", "unrecognized element <$(name(e))> in <behavior_rulesets>", :unrecognized)
        end
    end
    return Rules(rulesets, dead_cells)
end

function _readVersion!(r::_Reader, xml_root::XMLElement)
    text = attribute(xml_root, "version")
    isnothing(text) && return
    version = tryparse(VersionNumber, strip(text))
    if isnothing(version)
        _issue!(r, :error, "", "could not read version=\"$text\" as a format version")
    elseif version.major != FORMAT_VERSION.major
        _issue!(r, :error, "", "the file is format version $text, and this package reads version $(FORMAT_VERSION.major).x")
    elseif version > FORMAT_VERSION
        _issue!(r, :warning, "", "the file is format version $text, newer than the $(FORMAT_VERSION.major).$(FORMAT_VERSION.minor) this package knows; what it does not know is reported as unrecognized")
    end
    return
end

function _readRuleset(r::_Reader, e::XMLElement)
    cell_type = attribute(e, "name")
    if isnothing(cell_type) || isempty(strip(cell_type))
        _issue!(r, :error, "", "a <behavior_ruleset> has no `name` attribute", :missing)
        return nothing
    end
    rules = BehaviorRule[]
    for child in child_elements(e)
        if name(child) == "behavior"
            rule = _readBehavior(r, child, cell_type)
            isnothing(rule) || push!(rules, rule)
        else
            _issue!(r, r.unrecognized, "cell type '$cell_type'", "unrecognized element <$(name(child))> in <behavior_ruleset>", :unrecognized)
        end
    end
    return BehaviorRuleset(cell_type, rules)
end

# One behavior. Its errors are reported against it and the behavior is left out.
function _readBehavior(r::_Reader, e::XMLElement, cell_type::AbstractString)
    behavior = attribute(e, "name")
    if isnothing(behavior) || isempty(strip(behavior))
        _issue!(r, :error, "cell type '$cell_type'", "a <behavior> has no `name` attribute", :missing)
        return nothing
    end
    location = "behavior '$behavior' of cell type '$cell_type'"
    try
        _checkElements!(r, "behavior", e, location)
        type = _childText(e, "type", first(behaviorTypes()))
        mediator = _readMediator(r, e, location)
        return BehaviorRule(behavior, type, mediator, _float(e, "behavior_base"), _float(e, "behavior_saturation"))
    catch err
        err isa _Reported && return nothing
        err isa ArgumentError || rethrow()
        _issue!(r, :error, location, err.msg)
        return nothing
    end
end

# Report the child elements that are not expected, and abandon the rule if a required one is missing.
function _checkElements!(r::_Reader, kind::AbstractString, e::XMLElement, location::AbstractString)
    names = String[name(child) for child in child_elements(e)]
    issues = validateElements(kind, names; location=location, unrecognized=r.unrecognized)
    filter!(i -> i.kind != :no_signals, issues) #! reported once the signals are read
    append!(r.issues, issues)
    any(i -> i.kind == :missing, issues) && throw(_Reported())
    return
end

function _readMediator(r::_Reader, e::XMLElement, location::AbstractString)
    kind = _childText(e, "mediator", first(mediators()))
    decreasing = _readBranch(r, e, "decreasing_signals", location)
    increasing = _readBranch(r, e, "increasing_signals", location)
    mediator = Mediator(kind, decreasing, increasing, _float(e, "base_value"))
    _hasInputs(mediator) || _issue!(r, r.no_signals, location, "no signals in <decreasing_signals> or <increasing_signals>, so it holds its base value", :no_signals)
    return mediator
end

function _readBranch(r::_Reader, parent::XMLElement, tag::AbstractString, location::AbstractString)
    e = find_element(parent, tag)
    isnothing(e) && return Branch()
    branch_location = "<$tag> of $location"
    _checkElements!(r, tag, e, branch_location)
    return Branch(_readAggregator(r, e, branch_location), _float(e, "max_response"))
end

function _readAggregator(r::_Reader, e::XMLElement, location::AbstractString)
    kind = _childText(e, "aggregator", first(aggregators()))
    inputs = AbstractSignal[]
    for child in get_elements_by_tagname(e, "signal")
        input = _readSignal(r, child, location)
        isnothing(input) || push!(inputs, input)
    end
    return Aggregator(kind, inputs)
end

# One <signal>, or nothing for an aggregator with no signals and whatever only transforms one.
function _readSignal(r::_Reader, e::XMLElement, outer::AbstractString)
    raw_type = something(attribute(e, "type"), first(elementarySignalTypes()))
    type = canonicalSignalType(raw_type)
    isnothing(type) && throw(ArgumentError(_unknownSignalType(raw_type)))
    signal_name = attribute(e, "name")
    location = isnothing(signal_name) ? "$type signal in $outer" : "signal '$signal_name' in $outer"
    _checkElements!(r, type, e, location)

    if type == "mediator"
        return _readMediator(r, e, location)
    elseif type == "aggregator"
        isnothing(find_element(e, "max_response")) ||
            _issue!(r, :warning, location, "<max_response> has no effect in an aggregator that is an input", :no_effect)
        aggregator = _readAggregator(r, e, location)
        isempty(aggregator.inputs) || return aggregator
        _issue!(r, r.no_signals, location, "an aggregator with no signals is left out", :no_signals)
        return nothing
    elseif type == "constant"
        return ConstantSignal(_requiredFloat(e, "value"))
    end

    input = _readInput(r, e, signal_name, location)
    isnothing(input) && return nothing
    reference = type in _HAS_REFERENCE ? find_element(e, "reference") : nothing
    if !isnothing(reference)
        for child in child_elements(reference)
            name(child) in ("type", "value") ||
                _issue!(r, r.unrecognized, location, "unrecognized element <$(name(child))> in <reference>; expected one of type, value", :unrecognized)
        end
        value = _requiredFloat(reference, "value")
        increasing = _direction(reference)
    end

    if type == "partial_hill" || type == "hill"
        half_max, hill_power = _requiredFloat(e, "half_max"), _requiredFloat(e, "hill_power")
        if !isnothing(reference)
            #! in the file the half-max is a value of the signal; in the tree it is measured from the reference
            throwOnError(validateHillParameters(half_max, hill_power; reference=value, increasing=increasing))
            input = Reference(input, value, increasing)
            half_max = referenceDifference(half_max, value; increasing=increasing)
        end
        return type == "hill" ? Hill(input, half_max, hill_power) : PartialHill(input, half_max, hill_power)
    elseif type == "identity"
        return isnothing(reference) ? input : Reference(input, value, increasing)
    elseif type == "linear"
        return Linear(input, _requiredFloat(e, "signal_min"), _requiredFloat(e, "signal_max"), _direction(e))
    else
        return Heaviside(input, _requiredFloat(e, "threshold"), _direction(e))
    end
end

# What a transformer is applied to: the raw signal it names, or its one child signal.
function _readInput(r::_Reader, e::XMLElement, signal_name::Union{Nothing,AbstractString}, location::AbstractString)
    children = get_elements_by_tagname(e, "signal")
    if !isnothing(signal_name) && isempty(children)
        return RawSignal(signal_name, something(_bool(e, "applies_to_dead"), false))
    elseif isnothing(signal_name) && length(children) == 1
        isnothing(find_element(e, "applies_to_dead")) ||
            _issue!(r, :warning, location, "<applies_to_dead> has no effect on a signal that takes another signal; set it on the named signals inside", :no_effect)
        return _readSignal(r, children[1], location)
    end
    throw(ArgumentError("a signal must have either a `name` attribute or exactly one child <signal>"))
end

function _childText(e::XMLElement, child_name::AbstractString, default::AbstractString)
    child = find_element(e, child_name)
    isnothing(child) && return default
    text = strip(content(child))
    return isempty(text) ? default : text
end

function _float(e::XMLElement, child_name::AbstractString)
    child = find_element(e, child_name)
    isnothing(child) && return nothing
    text = strip(content(child))
    isempty(text) && return nothing
    value = tryparse(Float64, text)
    isnothing(value) && throw(ArgumentError("could not read <$child_name>$text</$child_name> as a number"))
    return value
end

function _requiredFloat(e::XMLElement, child_name::AbstractString)
    value = _float(e, child_name)
    isnothing(value) && throw(ArgumentError("missing required <$child_name>"))
    return value
end

function _bool(e::XMLElement, child_name::AbstractString)
    child = find_element(e, child_name)
    isnothing(child) && return nothing
    text = lowercase(strip(content(child)))
    isempty(text) && return nothing
    text in ("1", "true") && return true
    text in ("0", "false") && return false
    throw(ArgumentError("could not read <$child_name>$text</$child_name> as true or false; expected one of 0, 1, true, false"))
end

# The <type> child of a linear signal, a Heaviside signal, or a <reference>, as `increasing`.
function _direction(e::XMLElement)
    text = _childText(e, "type", first(directions()))
    direction = canonicalDirection(text)
    isnothing(direction) && throw(ArgumentError("unknown <type>$text</type>; expected one of $(join(directions(), ", "))"))
    return direction == "increasing"
end

# ─────────────────────────────────────────────────────────────────────────────
# Writing
# ─────────────────────────────────────────────────────────────────────────────

"""
    writeRules(path::AbstractString, rules::Rules; force::Bool=false) -> String

Write `rules` to `path` in format [`FORMAT_VERSION`](@ref) and return `path`.
An existing file is replaced only with `force=true`. Every name and default is
written out, so the file does not depend on the defaults of the program that
reads it, and [`readRules`](@ref) of the file returns rules equal to `rules`.

Signals that would otherwise look the same within one parent, such as two
signals that read the same raw signal, are given `id` attributes `1, 2, …`.
"""
function writeRules(path::AbstractString, rules::Rules; force::Bool=false)
    !force && isfile(path) && throw(ArgumentError("$path already exists. Pass force=true to replace it."))
    doc = XMLDocument()
    try
        xml_root = create_root(doc, "behavior_rulesets")
        set_attribute(xml_root, "version", "$(FORMAT_VERSION.major).$(FORMAT_VERSION.minor)")
        set_attribute(xml_root, "dead_cells", String(rules.dead_cells))
        for ruleset in rules.rulesets
            ruleset_e = new_child(xml_root, "behavior_ruleset")
            set_attribute(ruleset_e, "name", ruleset.cell_type)
            for rule in ruleset.rules
                e = new_child(ruleset_e, "behavior")
                set_attribute(e, "name", rule.behavior)
                _child!(e, "type", rule.type)
                _child!(e, "behavior_base", rule.behavior_base)
                _child!(e, "behavior_saturation", rule.behavior_saturation)
                _writeMediator!(e, rule.mediator)
            end
        end
        save_file(doc, path)
    finally
        free(doc)
    end
    return path
end

_child!(::XMLElement, ::AbstractString, ::Nothing) = nothing
_child!(e::XMLElement, tag::AbstractString, value::Bool) = add_text(new_child(e, tag), value ? "1" : "0")
_child!(e::XMLElement, tag::AbstractString, value) = add_text(new_child(e, tag), string(value))

_directionName(increasing::Bool) = increasing ? "increasing" : "decreasing"

function _writeMediator!(e::XMLElement, m::Mediator)
    _child!(e, "mediator", m.kind)
    _child!(e, "base_value", m.base_value)
    for (tag, branch) in (("decreasing_signals", m.decreasing), ("increasing_signals", m.increasing))
        isempty(branch.aggregator.inputs) && isnothing(branch.max_response) && continue
        branch_e = new_child(e, tag)
        _child!(branch_e, "aggregator", branch.aggregator.kind)
        _child!(branch_e, "max_response", branch.max_response)
        _writeInputs!(branch_e, branch.aggregator.inputs)
    end
    return
end

# What tells sibling signals apart in a file: the raw signal they name, or else their type.
function _siblingKey(s::AbstractSignal)
    named = _namedInput(s)
    return isnothing(named) ? ("type", _signalType(s)) : ("name", named.name)
end

# The raw signal whose name goes on the element of `s`, if there is one.
_namedInput(s::RawSignal) = s
_namedInput(s::Union{Linear,Heaviside,Reference}) = s.input isa RawSignal ? s.input : nothing
function _namedInput(s::Union{PartialHill,Hill})
    input = s.input isa Reference ? s.input.input : s.input
    return input isa RawSignal ? input : nothing
end
_namedInput(::AbstractSignal) = nothing

function _writeInputs!(parent::XMLElement, inputs::Vector{AbstractSignal})
    keys = map(_siblingKey, inputs)
    seen = Dict{Tuple{String,String},Int}()
    for (input, key) in zip(inputs, keys)
        e = new_child(parent, "signal")
        n = seen[key] = get(seen, key, 0) + 1
        _fill!(e, input)
        count(==(key), keys) > 1 && set_attribute(e, "id", string(n))
    end
    return
end

# Name the raw signal on the element, or write the input as a child signal.
function _writeInput!(e::XMLElement, input::AbstractSignal)
    if input isa RawSignal
        _child!(e, "applies_to_dead", input.applies_to_dead)
    else
        _fill!(new_child(e, "signal"), input)
    end
    return
end

_start!(e::XMLElement, input::AbstractSignal, type::AbstractString) =
    (input isa RawSignal && set_attribute(e, "name", input.name); set_attribute(e, "type", type); nothing)

function _writeReference!(e::XMLElement, reference::Reference)
    reference_e = new_child(e, "reference")
    _child!(reference_e, "type", _directionName(reference.increasing))
    _child!(reference_e, "value", reference.value)
    return
end

function _fill!(e::XMLElement, s::RawSignal)
    _start!(e, s, "identity")
    _writeInput!(e, s)
end

function _fill!(e::XMLElement, s::Reference)
    _start!(e, s.input, "identity")
    _writeReference!(e, s)
    _writeInput!(e, s.input)
end

function _fill!(e::XMLElement, s::Union{PartialHill,Hill})
    reference = s.input isa Reference ? s.input : nothing
    input = isnothing(reference) ? s.input : reference.input
    _start!(e, input, _signalType(s))
    _child!(e, "half_max", isnothing(reference) ? s.half_max : _fileHalfMax(s.half_max, reference))
    _child!(e, "hill_power", s.hill_power)
    isnothing(reference) || _writeReference!(e, reference)
    _writeInput!(e, input)
end

function _fill!(e::XMLElement, s::Linear)
    _start!(e, s.input, "linear")
    _child!(e, "type", _directionName(s.increasing))
    _child!(e, "signal_min", s.signal_min)
    _child!(e, "signal_max", s.signal_max)
    _writeInput!(e, s.input)
end

function _fill!(e::XMLElement, s::Heaviside)
    _start!(e, s.input, "heaviside")
    _child!(e, "type", _directionName(s.increasing))
    _child!(e, "threshold", s.threshold)
    _writeInput!(e, s.input)
end

function _fill!(e::XMLElement, s::ConstantSignal)
    set_attribute(e, "type", "constant")
    _child!(e, "value", s.value)
end

function _fill!(e::XMLElement, s::Aggregator)
    set_attribute(e, "type", "aggregator")
    _child!(e, "aggregator", s.kind)
    _writeInputs!(e, s.inputs)
end

function _fill!(e::XMLElement, s::Mediator)
    set_attribute(e, "type", "mediator")
    _writeMediator!(e, s)
end

#=
The half-max to write for a Hill signal with a reference: the value of the
signal at which the response is half. The tree holds its distance from the
reference, and adding the reference back can be one ulp off the number the
file first had, so take the shortest number that reads back as the same tree.
=#
function _fileHalfMax(distance::Float64, reference::Reference)
    half_max = reference.increasing ? reference.value + distance : reference.value - distance
    for digits in 1:17
        candidate = round(half_max; sigdigits=digits)
        referenceDifference(candidate, reference.value; increasing=reference.increasing) == distance && return candidate
    end
    return half_max
end
