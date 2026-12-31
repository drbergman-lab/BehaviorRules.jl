export readRules, writeRules

#=
Reading and writing a rules file. The extension of the file says which format it
is in: a `.csv` file is CSV, and any other is XML. The XML format is in xml.jl.
The CSV format is in ext/BehaviorRulesCSVExt.jl, which Julia loads when the CSV
package is loaded, so that a program without CSV files does not load it.
=#

"""
    readRules(path::AbstractString; unrecognized=:warning, no_signals=:warning) -> Rules
    readRules(root::LightXML.XMLElement; kwargs...) -> Rules

Read a rules file, or a `<behavior_rulesets>` element that is already parsed,
into [`Rules`](@ref). A file whose name ends in `.csv` is read as CSV, which
needs the CSV package (`using CSV`), and any other file as XML. The formats are
described on the file format and CSV format pages of the documentation.

Every error in an XML file is collected and thrown as one `ArgumentError`.
Warnings are logged. Two findings are warnings by default and errors on
request, as in [`validateElements`](@ref):

- `unrecognized`: an element, or an attribute of the root, that is not part of
  the format. It is skipped.
- `no_signals`: a behavior or mediator with no signals, which holds its base
  value, or an aggregator with no signals used as an input, which is left out.

A CSV file has neither, so there these have no effect. A value in a CSV file
that a rule cannot have throws an `ArgumentError` that shows the rows it is in.

To get the findings in an XML file as a report instead of an exception, use
[`validateRulesFile`](@ref).
"""
function readRules(path::AbstractString; unrecognized::Symbol=:warning, no_signals::Symbol=:warning)
    isfile(path) || throw(ArgumentError("Rules file not found: $path"))
    _isCSV(path) || return _readXML(String(path); unrecognized=unrecognized, no_signals=no_signals)
    _checkCSVLoaded()
    return _readCSV(String(path))
end

"""
    writeRules(path::AbstractString, rules::Rules; force::Bool=false) -> String

Write `rules` to `path` and return `path`. An existing file is replaced only
with `force=true`. A file whose name ends in `.csv` is written as CSV, which
needs the CSV package (`using CSV`), and any other file as XML.

An XML file is in format [`FORMAT_VERSION`](@ref). Every name and default is
written out, so the file does not depend on the defaults of the program that
reads it, and [`readRules`](@ref) of the file returns rules equal to `rules`.
Signals that would otherwise look the same within one parent, such as two
signals that read the same raw signal, are given `id` attributes `1, 2, …`.

A CSV file holds less. A row is one transformer of one named signal, and the
type of a rule, its base value, its mediator, and its aggregators are written as
comments. Reading the file therefore gives the same rules only when they are
setters without a base value, with the default mediator and aggregators and
nothing nested. A side of a rule with no max response is written with a warning
and an empty `max_response`, which [`readRules`](@ref) does not accept: give
the file one before reading it. A signal that is not one transformer of one named signal throws
an [`UnsupportedSignalTypeError`](@ref).
"""
function writeRules(path::AbstractString, rules::Rules; force::Bool=false)
    !force && isfile(path) && throw(ArgumentError("$path already exists. Pass force=true to replace it."))
    if _isCSV(path)
        _checkCSVLoaded()
        _writeCSV(String(path), rules)
    else
        _writeXML(String(path), rules)
    end
    return path
end

_isCSV(path::AbstractString) = lowercase(splitext(path)[2]) == ".csv"

# The methods of these are in ext/BehaviorRulesCSVExt.jl.
function _readCSV end
function _writeCSV end

_checkCSVLoaded() = isnothing(Base.get_extension(@__MODULE__, :BehaviorRulesCSVExt)) &&
    throw(ArgumentError("A CSV rules file needs the CSV package. Run `using CSV` first."))
