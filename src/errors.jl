export UnsupportedRuleError, MissingSignalError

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
