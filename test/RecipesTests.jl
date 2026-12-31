using BehaviorRules, RecipesBase, Test

#! a plotting package such as Plots defines this; the recipe asks it about every attribute it sets
RecipesBase.is_key_supported(::Symbol) = true
_plotData(rule; kwargs...) = only(RecipesBase.apply_recipe(Dict{Symbol,Any}(kwargs), rule))

@testset "Recipe — a line and a heatmap" begin
    rule = BehaviorRule("speed", Mediator(; decreasing=Branch([Linear("y", 0, 1)], 0; kind=:sum),
                                            increasing=Branch([Linear("x", 0, 1)], 1; kind=:sum), base_value=0))
    ranges = Dict("x" => (0.0, 1.0), "y" => (0.0, 1.0))
    line = _plotData(rule; vary="x", fixed=Dict("y" => 0.0), n=3, signal_ranges=ranges)
    @test line.args == ([0.0, 0.5, 1.0], [0.0, 0.5, 1.0])
    @test line.plotattributes[:seriestype] == :line
    @test (line.plotattributes[:xguide], line.plotattributes[:yguide]) == ("x", "speed")
    @test length(first(_plotData(rule; vary="x").args)) == 200

    heatmap = _plotData(rule; vary=("x", "y"), n=2, signal_ranges=ranges)
    @test heatmap.args == ([0.0, 1.0], [0.0, 1.0], [0.0 1.0; 0.0 0.0])
    @test heatmap.plotattributes[:seriestype] == :heatmap
    @test (heatmap.plotattributes[:xguide], heatmap.plotattributes[:yguide]) == ("x", "y")

    #! the value of a rate is a rate of change
    rate = BehaviorRule("speed", Mediator(; decreasing=Branch(["x"], -1), base_value=0); type=:accumulator, behavior_saturation=1)
    @test _plotData(rate; vary="x").plotattributes[:yguide] == "d(speed)/dt"

    @test_throws ArgumentError _plotData(rule)
    @test_throws ArgumentError _plotData(rule; vary=1)
end
