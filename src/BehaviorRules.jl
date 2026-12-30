"""
    BehaviorRules

The specification of signal → behavior rules for agent-based models: the
accepted names, checks on rule parameters, and the response formulas, as
functions of plain strings and numbers.
"""
module BehaviorRules

include("errors.jl")
include("names.jl")
include("validate.jl")
include("formulas.jl")

end
