export UnsupportedRuleError

"""
    UnsupportedRuleError(reason::String)

Thrown when a rule uses a feature that cannot be evaluated here, such as a
`custom` aggregator or mediator, whose formula is supplied by the simulator.
"""
struct UnsupportedRuleError <: Exception
    reason::String
end
Base.showerror(io::IO, e::UnsupportedRuleError) = print(io, "UnsupportedRuleError: ", e.reason)
