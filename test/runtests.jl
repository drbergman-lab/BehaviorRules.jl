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
end
