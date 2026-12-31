export UnsupportedRuleError, MissingSignalError, UnsupportedSignalTypeError

"""
    UnsupportedRuleError(reason::String)

Thrown when a rule uses a feature that cannot be evaluated here, such as a
`custom` aggregator or mediator, whose formula is supplied by the simulator.
"""
struct UnsupportedRuleError <: Exception
    reason::String
end
Base.showerror(io::IO, e::UnsupportedRuleError) = print(io, "UnsupportedRuleError: ", e.reason)

"""
    MissingSignalError(name::String)

Thrown by [`evaluateSignal`](@ref) and [`evaluateRule`](@ref) when the values
they are given do not include the raw signal `name`, and by [`bindRule`](@ref)
when there is no reader for it.
"""
struct MissingSignalError <: Exception
    name::String
end
Base.showerror(io::IO, e::MissingSignalError) = print(io, "MissingSignalError: no value supplied for signal '", e.name, "'")

"""
    UnsupportedSignalTypeError

Thrown by [`writeRules`](@ref) for a signal that a row of a CSV file cannot
hold, which is anything but one transformer of one named signal. The fields
`cell_type`, `behavior_name`, `signal_name`, and `signal_type` say which one it
is.
"""
struct UnsupportedSignalTypeError <: Exception
    cell_type::String
    behavior_name::String
    signal_name::String
    signal_type::String
end

function Base.showerror(io::IO, err::UnsupportedSignalTypeError)
    println(io, """
    Signal `$(err.signal_name)` of type `$(err.signal_type)` for cell type $(err.cell_type) in behavior $(err.behavior_name) cannot be written as a CSV row.
    A CSV row holds one of $(join(elementarySignalTypes(), ", ")) of one named signal.
    """)
end
