#=
How rules are printed. A rule is its type and behavior, then its mediator and
the signals of each side in a box. A ruleset is its cell type, then its rules,
and `Rules` is its rulesets. A base value that a rule leaves to the simulator is
printed as `base`.
=#

function Base.show(io::IO, rule::BehaviorRule)
    #! as in evaluateRule: without a base value of its own, a setter takes the cell type's and a rate is 0
    lines = split(_describe(rule.mediator, something(rule.mediator.base_value, ruleType(rule) === :setter ? "base" : 0.0)), '\n')
    width = maximum(textwidth, lines)
    border = '#'^(width + 6)
    print(io, uppercasefirst(string(ruleType(rule))), " of ", rule.behavior)
    ruleType(rule) === :setter ||
        print(io, " from ", _valueOr(rule.behavior_base, "base"), " to ", _valueOr(rule.behavior_saturation, "saturation"))
    println(io, ":\n", border)
    foreach(line -> println(io, "#  ", rpad(line, width), "  #"), lines)
    print(io, border)
end

function Base.show(io::IO, ruleset::BehaviorRuleset)
    print(io, "Rules for ", ruleset.cell_type, ":")
    isempty(ruleset.rules) && return print(io, " none")
    print(io, "\n  ", join((_indent(string(rule), 2) for rule in ruleset.rules), "\n\n  "))
end

Base.show(io::IO, rules::Rules) = isempty(rules.rulesets) ? print(io, "No rules") : join(io, rules.rulesets, "\n\n")

# A number without a trailing ".0" or the last digits of a rounding error.
_numberText(x::Real) = replace(string(round(Float64(x); sigdigits=10)), r"\.0(?=e|$)" => "")
_numberText(name::String) = name
_valueOr(x::Union{Nothing,Real}, name::String) = _numberText(something(x, name))

_indent(text::AbstractString, n::Int) = replace(text, "\n" => "\n" * " "^n)
_countSignals(n::Int) = "$n signal$(n == 1 ? "" : "s")"
_deadText(applies_to_dead::Bool) = applies_to_dead ? " [applies to dead]" : ""

_describe(m::Mediator) = _describe(m, something(m.base_value, "base"))
function _describe(m::Mediator, base::Union{Real,String})
    #! a max response that was omitted is the base value
    limits = (something(m.decreasing.max_response, base), base, something(m.increasing.max_response, base))
    header = "$(mediatorType(m)) mediator (min ≤ base ≤ max) = ($(join(map(_numberText, limits), " ≤ ")))"
    sides = ["> $name signal$(length(branch.aggregator.inputs) == 1 ? "" : "s")\n$(_describe(branch.aggregator))"
             for (name, branch) in ("Decreasing" => m.decreasing, "Increasing" => m.increasing) if !isempty(branch.aggregator.inputs)]
    isempty(sides) && return "$header with no signals"
    return "$header\n$('-'^textwidth(header))\n$(join(sides, "\n\n"))"
end

function _describe(a::Aggregator)
    lines = ["$(aggregatorType(a)) aggregator with $(_countSignals(length(a.inputs))):"]
    for (i, input) in enumerate(a.inputs)
        label = "  [$i] "
        push!(lines, label * _indent(_describe(input), length(label)))
    end
    return join(lines, '\n')
end

_describe(s::ConstantSignal) = "Constant ($(_numberText(s.value)))$(_deadText(s.applies_to_dead))"

function _describe(s::AbstractSignal)
    e = _elementary(s)
    #! a transformer of another signal: what it does, then what it transforms
    isnothing(e) && return "$(_describe(s, "the signal below")):\n  $(_indent(_describe(s.input), 2))"
    input = isnothing(e.reference) || e.reference === s ? e.raw.name : _describe(e.reference, e.raw.name)
    return _describe(s, input) * _deadText(e.raw.applies_to_dead)
end

# What a transformer does to `input`, the text for its input.
_describe(::RawSignal, input::String) = input
_describe(s::Reference, input::String) = "$(_directionName(isIncreasing(s))) $input from $(_numberText(s.value))"
_describe(s::PartialHill, input::String) = "Partial Hill on $input with $(_hillText(s))"
_describe(s::Hill, input::String) = "Hill on $input with $(_hillText(s))"
_describe(s::Linear, input::String) = "$(_directionName(isIncreasing(s))) $input linearly from $(_numberText(s.signal_min)) to $(_numberText(s.signal_max))"
_describe(s::Heaviside, input::String) = "$(_directionName(isIncreasing(s))) $input with threshold at $(_numberText(s.threshold))"
_hillText(s::Union{PartialHill,Hill}) = "γ=$(_numberText(s.half_max_distance)) and n=$(_numberText(s.hill_power))"
