using BehaviorRules
using Test

@testset "BehaviorRules.jl" begin
    include("./NamesTests.jl")
    include("./ValidateTests.jl")
    include("./FormulaTests.jl")
end
