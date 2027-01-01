"""
    BehaviorRules

The specification of signal → behavior rules for agent-based models: the
accepted names, checks on rule parameters, the response formulas, the rules
as a tree of types, the XML and CSV file formats for them, and plots of them.
"""
module BehaviorRules

include("errors.jl")
include("names.jl")
include("validate.jl")
include("formulas.jl")
#=
Every shape of rule is its own type (see signals.jl). Only evaluation gains
from that, so only evaluate.jl is compiled for each shape. The files between
`@nospecialize` and `@specialize` make, read, check, rewrite, and write rules
of any shape, and are compiled once.
=#
@nospecialize
include("signals.jl")
include("rules.jl")
include("tree_support.jl")
include("bind.jl")
include("dead_cells.jl")
include("profiles.jl")
include("files.jl")
include("xml.jl")
include("html.jl")
include("show.jl")
include("summarize.jl")
include("sweep.jl")
@specialize
include("evaluate.jl")

end
