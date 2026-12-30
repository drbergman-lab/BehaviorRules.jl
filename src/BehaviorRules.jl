"""
    BehaviorRules

The specification of signal → behavior rules for agent-based models: the
accepted names, checks on rule parameters, the response formulas, the rules
as a tree of types, and the XML file format for them.
"""
module BehaviorRules

include("errors.jl")
include("names.jl")
include("validate.jl")
include("formulas.jl")
include("tree.jl")
include("evaluate.jl")
include("bound.jl")
include("dead_cells.jl")
include("profiles.jl")
include("xml.jl")

end
