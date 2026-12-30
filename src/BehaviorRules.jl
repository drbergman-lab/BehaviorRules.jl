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
#=
Every shape of rule is its own type. Evaluation is compiled for each one, which
is what makes it fast. The code from here on reads, checks, rewrites, and
writes rules of any shape and gains nothing from that, so it is compiled once.
=#
@nospecialize
include("bind.jl")
include("dead_cells.jl")
include("profiles.jl")
include("xml.jl")
@specialize

end
