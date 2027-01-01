using BehaviorRules
using Test

@testset "BehaviorRules.jl" begin
    include("./NamesTests.jl")
    include("./ValidateTests.jl")
    include("./FormulaTests.jl")
    include("./TreeTests.jl")
    include("./EvaluateTests.jl")
    include("./BoundTests.jl")
    include("./XMLTests.jl")
    include("./CSVTests.jl")
    include("./EvaluateBehaviorTests.jl")
    include("./SweepTests.jl")
    include("./RecipesTests.jl")
    include("./HTMLTests.jl")
    include("./SummarizeTests.jl")
    include("./ShowTests.jl")
    include("./MultiSignalTests.jl")
end
