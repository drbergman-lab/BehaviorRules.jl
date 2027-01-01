module BehaviorRulesCSVExt

using BehaviorRules
using BehaviorRules: _checkSignalName, _elementary
using CSV

#=
Rules as a CSV file. A row is one elementary signal acting on one behavior:

    cell_type,(s₁) signal (s₂),response (s₃),behavior,max_response,p₁,p₂,applies_to_dead

Rows for the same cell type and behavior make one rule: the signals of the rows
that say `increases` are its increasing signals and those of the rows that say
`decreases` its decreasing ones.
=#

#! as in src/BehaviorRules.jl: rules of any shape are compiled once
@nospecialize

# The signals and max response of one side of a rule, as the rows give them.
mutable struct _CSVBranch
    inputs::Vector{AbstractSignal}
    max_response::Union{Nothing,Float64}
end
_CSVBranch() = _CSVBranch(AbstractSignal[], nothing)

const _COLUMNS = (cell_type=String, signal=String, response=String, behavior=String, max_response=Float64,
                  p₁=Float64, p₂=Float64, applies_to_dead=Bool)

function BehaviorRules._readCSV(path::String)
    rows = _readRows(path; types=collect(values(_COLUMNS)),
                     truestrings=["true", "True", "TRUE", "1"], falsestrings=["false", "False", "FALSE", "0"])
    header = findfirst(_isHeaderRow, rows)
    if !isnothing(header)
        #! read again as text: the names of the number columns did not parse as numbers
        row = _readRows(path; types=String)[header]
        throw(ArgumentError("The following CSV row looks like a header row, which a CSV file of rules does not have. Delete the row or start it with '//' to make it a comment:\n\t$(_rowText(row))"))
    end
    return _rulesFromRows(rows)
end

function _readRows(path::String; kwargs...)
    file = CSV.File(path; header=collect(keys(_COLUMNS)), comment="//", kwargs...)
    return [map(name -> getproperty(row, name), NamedTuple{keys(_COLUMNS)}(keys(_COLUMNS))) for row in file]
end

#=
Whether a row holds the names of the first columns rather than a rule. Only
`cell_type` and `signal` are compared, because the names of the others vary. A
cell type and a signal can have these names too, so a row with a response that
a rule can have is not a header.
=#
function _isHeaderRow(row)
    _columnName(row.cell_type) == "celltype" && _columnName(row.signal) == "signal" || return false
    return ismissing(row.response) || !startswith(row.response, r"increases|decreases")
end

# "Cell type" -> "celltype" and "(s₁) signal (s₂)" -> "signal", as in the comment that _exportCSV writes
_columnName(::Missing) = ""
_columnName(name::AbstractString) = replace(lowercase(name), r"\([^)]*\)|[\s_-]" => "")

function _rulesFromRows(rows)
    #! cell types and behaviors keep the order they first appear in
    cell_types = String[]
    behaviors = Dict{String,Vector{String}}()
    branches = Dict{Tuple{String,String},NTuple{2,_CSVBranch}}()
    for row in rows
        cell_type, behavior = row.cell_type, row.behavior
        ismissing(row.applies_to_dead) && throw(ArgumentError("The following CSV row is missing applies_to_dead. The row is likely missing a column:\n\t$(_rowText(row))"))
        response, signal = _showRowsOnError(() -> _signalFromRow(row), (row,))
        if !haskey(behaviors, cell_type)
            push!(cell_types, cell_type)
            behaviors[cell_type] = String[]
        end
        decreasing, increasing = get!(branches, (cell_type, behavior)) do
            push!(behaviors[cell_type], behavior)
            (_CSVBranch(), _CSVBranch())
        end
        branch = response == "decreases" ? decreasing : increasing
        max_response = row.max_response
        ismissing(max_response) && throw(ArgumentError("The following CSV row has no max_response, which every row must give:\n\t$(_rowText(row))"))
        @assert isnothing(branch.max_response) || branch.max_response == max_response "The rows for cell type $(cell_type) and behavior $(behavior) give two max responses for '$(response)': $(branch.max_response) and $(max_response)."
        branch.max_response = max_response
        push!(branch.inputs, signal)
    end
    rulesets = map(cell_types) do cell_type
        rules = map(behaviors[cell_type]) do behavior
            decreasing, increasing = branches[(cell_type, behavior)]
            rule_rows = [row for row in rows if row.cell_type == cell_type && row.behavior == behavior]
            mediator = _showRowsOnError(rule_rows) do
                Mediator(; decreasing=Branch(decreasing.inputs, decreasing.max_response),
                           increasing=Branch(increasing.inputs, increasing.max_response))
            end
            BehaviorRule(behavior, mediator)
        end
        BehaviorRuleset(cell_type, rules)
    end
    return Rules(rulesets)
end

# Call `f`, and add the CSV rows it works on to the message of an ArgumentError.
function _showRowsOnError(f::Function, rows)
    try
        return f()
    catch err
        err isa ArgumentError || rethrow()
        throw(ArgumentError("$(err.msg)\nin the CSV:\n\t$(join(map(_rowText, rows), "\n\t"))"))
    end
end

# A row as the file has it, except for how its numbers are spelled.
_rowText(row) = join((ismissing(x) ? "" : x isa Bool ? Int(x) : x for x in row), ",")

function _signalFromRow(row)
    name, reference, increasing = _parseSignalColumn(row.signal)
    response, type = _parseResponseColumn(row.response)
    p₁, p₂ = row.p₁, row.p₂
    raw = RawSignal(name, row.applies_to_dead)
    @assert isnothing(reference) || type in ("partial_hill", "hill", "identity") "A signal 'from' a value must be a partial_hill, hill, or identity signal. Found $(type) for signal $(name)."
    input = isnothing(reference) ? raw : Reference(raw, reference; increasing=increasing)
    if type in ("partial_hill", "hill")
        return response, (type == "hill" ? Hill(input, p₁, p₂) : PartialHill(input, p₁, p₂))
    elseif type == "identity"
        @assert ismissing(p₁) "Identity signal does not take any parameters. Found p₁=$(p₁)."
        @assert ismissing(p₂) "Identity signal does not take any parameters. Found p₂=$(p₂)."
        return response, input
    elseif type == "linear"
        return response, Linear(raw, p₁, p₂; increasing=increasing)
    end
    @assert ismissing(p₂) "Found a second parameter for a Heaviside signal. Only one parameter (threshold) is allowed. Found threshold=$(p₁) and p₂=$(p₂)"
    return response, Heaviside(raw, p₁; increasing=increasing)
end

# "(decreasing) oxygen (from 5.0)" -> ("oxygen", 5.0, false)
function _parseSignalColumn(signal::AbstractString)
    increasing = true
    if startswith(signal, "(")
        close = findfirst(')', signal)
        direction = canonicalDirection(signal[2:prevind(signal, close)])
        isnothing(direction) && throw(ArgumentError("Unknown direction '$(signal[2:prevind(signal, close)])' in signal '$signal'. Expected one of $(join(directions(), ", "))."))
        increasing = direction == "increasing"
        signal = lstrip(signal[nextind(signal, close):end])
    end
    reference = nothing
    from = match(r"^(.*)\(from\s+(\S+)\s*\)$", signal)
    if !isnothing(from)
        reference = tryparse(Float64, from[2])
        isnothing(reference) && throw(ArgumentError("Could not read '$(from[2])' as a number in signal '$signal'."))
        signal = rstrip(from[1])
    end
    _checkSignalName(signal) #! for a more helpful error than the next line gives
    endswith(signal, ")") && throw(ArgumentError("Unrecognized signal '$signal'. The only text in parentheses that can follow the name of a signal is '(from <value>)', such as 'oxygen (from 5.0)'."))
    return String(signal), reference, increasing
end

# "increases (hill)" -> ("increases", "hill")
function _parseResponseColumn(response::AbstractString)
    type = first(elementarySignalTypes())
    if endswith(response, ")")
        open = findlast('(', response)
        name = response[nextind(response, open):prevind(response, lastindex(response))]
        type = canonicalSignalType(name)
        (isnothing(type) || !(type in elementarySignalTypes())) &&
            throw(ArgumentError("Unknown signal type '$name'. Expected one of $(join(elementarySignalTypes(), ", "))."))
        response = rstrip(response[1:prevind(response, open)])
    end
    @assert response in ("increases", "decreases") "response must be either 'increases' or 'decreases'. Found '$response'."
    return String(response), type
end

function BehaviorRules._writeCSV(path::String, rules::Rules)
    #! build the text first so that a rule that cannot be written leaves no partial file
    text = sprint(_exportCSV, rules)
    write(path, text)
    return
end

function _exportCSV(io::IO, rules::Rules)
    println(io, "// Rules Export\n")
    println(io, "// This file was generated by BehaviorRules.jl\n")
    println(io, "// README:")
    println(io, "/" ^ 130)
    println(io, "// cell_type,(s₁) signal (s₂),response (s₃),behavior,max_response,p₁,p₂,applies_to_dead")
    println(io, "// s₁: if 'decreasing', then as the signal decreases, the behavior <response>; (s₁) omitted if 'increasing'")
    println(io, "// s₂: if 'from <value>', then the signal affects the behavior from <value> onwards (depending on s₁); omitted implies 'from 0.0'")
    println(io, "// s₃: the type of function (one of 'partial_hill', 'hill', 'identity', 'linear', 'heaviside'); (s₃) omitted if 'partial_hill'")
    println(io, "// pᵢ: the parameters for the function:")
    println(io, "//   - half_max and hill_power for partial_hill and hill")
    println(io, "//   - none for identity; leave both empty, i.e. '<max_response>,,,<applies_to_dead>'")
    println(io, "//   - signal_min and signal_max for linear")
    println(io, "//   - threshold for heaviside; leave p₂ empty, i.e. '...,<threshold>,,<applies_to_dead>'")
    println(io, "/" ^ 130 * "\n\n")
    for ruleset in rules.rulesets
        println(io, "// $(ruleset.cell_type)")
        for rule in ruleset.rules
            println(io, "// └─$(rule.behavior)")
            _exportMediator(io, ruleset.cell_type, rule.behavior, rule.mediator, 2, nothing; type=ruleType(rule))
        end
        println(io, "")
    end
end

#=
`max_response` is the one of the side of the rule this mediator is in, which a
side of a nested mediator uses if it has none of its own. `type` is the
behavior type, for the mediator of the rule itself.
=#
function _exportMediator(io::IO, cell_type, behavior, mediator::Mediator, indent::Int, max_response; type=nothing)
    if isnothing(type)
        println(io, "// $("  " ^ indent)└─mediate using a $(mediatorType(mediator)) mediator")
        indent += 1
    else
        base = isnothing(mediator.base_value) ? "" : " with base value $(mediator.base_value)"
        println(io, "// $("  " ^ (indent - 1))└─$(type)$(base) using a $(mediatorType(mediator)) mediator")
    end
    for (branch, direction, response) in ((mediator.decreasing, "decreasing", :decreases), (mediator.increasing, "increasing", :increases))
        isempty(branch.aggregator.inputs) && continue
        branch_max = something(branch.max_response, max_response, Some(nothing))
        #! a row has no way to leave its max response to the simulator
        isnothing(branch_max) && throw(ArgumentError("The rule for behavior $(behavior) of cell type $(cell_type) has no max response for its $(direction) signals, which every row of a CSV file must give. Give the rule one, or write an XML file."))
        println(io, "// $("  " ^ indent)└─$(direction) to $(branch_max) using a $(aggregatorType(branch.aggregator)) aggregator")
        _exportAggregator(io, cell_type, behavior, branch.aggregator, response, indent + 1, branch_max)
    end
end

function _exportAggregator(io::IO, cell_type, behavior, aggregator::Aggregator, response::Symbol, indent::Int, max_response)
    for input in aggregator.inputs
        #! a composite signal is one entry in this aggregator, not the end of it:
        #! recurse into it and carry on with its siblings
        if input isa Mediator
            _exportMediator(io, cell_type, behavior, input, indent, max_response)
        elseif input isa Aggregator
            _exportAggregator(io, cell_type, behavior, input, response, indent, max_response)
        else
            println(io, _csvRow(cell_type, behavior, input, response, max_response))
        end
    end
end

function _csvRow(cell_type, behavior, signal::AbstractSignal, response::Symbol, max_response)
    e = _elementary(signal)
    isnothing(e) && throw(UnsupportedSignalTypeError(cell_type, behavior, join(rawSignalNames(signal), ", "), lowercase(string(nameof(typeof(signal))))))
    s = e.signal
    name = e.raw.name
    if !isnothing(e.reference)
        name = (isIncreasing(e.reference) ? "" : "(decreasing) ") * "$(name) (from $(e.reference.value))"
    elseif s isa Union{Linear,Heaviside} && !isIncreasing(s)
        name = "(decreasing) $(name)"
    end
    p₁, p₂ = if s isa Union{PartialHill,Hill}
        (s.half_max, s.hill_power)
    elseif s isa Linear
        (s.signal_min, s.signal_max)
    elseif s isa Heaviside
        (s.threshold, "")
    else
        ("", "")
    end
    type = e.type == first(elementarySignalTypes()) ? "" : " ($(e.type))"
    return join((cell_type, name, "$(response)$(type)", behavior, max_response, p₁, p₂, e.raw.applies_to_dead ? 1 : 0), ",")
end

@specialize

end
