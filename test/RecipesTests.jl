using BehaviorRules, RecipesBase, Test
using BehaviorRules: _doseResponse1D, _doseResponse2D

const _FIXTURE = joinpath(@__DIR__, "assets", "extended_cell_rules.xml")

@testset "_doseResponse1D — tent shape" begin
    rulesets = readRules(_FIXTURE)
    by = Dict(rs.cell_type => rs for rs in rulesets)
    b = by["tent"].rules[1]
    xs, ys = _doseResponse1D(b; vary="time",
                             signal_ranges=Dict("time"=>(0.0, 60.0)),
                             n=61, b_base=0.0)
    @test length(xs) == 61
    @test length(ys) == 61
    @test xs[1]   == 0.0
    @test xs[end] == 60.0
    @test ys[findfirst(==(0.0),  xs)] ≈ 0.0
    @test ys[findfirst(==(20.0), xs)] ≈ 1.0
    @test ys[findfirst(==(45.0), xs)] ≈ 0.5
    @test ys[findfirst(==(60.0), xs)] ≈ 0.0
end

@testset "_doseResponse1D — defaults to suggested range and midpoints for fixed" begin
    rulesets = readRules(_FIXTURE)
    by = Dict(rs.cell_type => rs for rs in rulesets)
    b = by["increasing_partial_hill"].rules[1]
    xs, ys = _doseResponse1D(b; vary="time", n=50, b_base=0.0)
    @test issorted(xs)
    @test all(0 .≤ ys .≤ 1.0 + 1e-9)
end

@testset "_doseResponse1D — multi-occurrence range aggregation (tent)" begin
    # tent has two `time` Linear signals — increasing on (10,20) and on (40,50).
    # The default range should span both, and the lower bound should be ≥ 0.
    rulesets = readRules(_FIXTURE)
    by = Dict(rs.cell_type => rs for rs in rulesets)
    b = by["tent"].rules[1]
    xs, _ = _doseResponse1D(b; vary="time", n=20)
    @test xs[1]   ≥ 0
    @test xs[1]   < 10                # below the first linear's signal_min
    @test xs[end] > 50                # past the second linear's signal_max
end

@testset "_doseResponse2D — sanity over a hand-built behavior" begin
    # Two distinct raw signals 'x' (increasing) and 'y' (increasing); use
    # 'sum' aggregators so a single signal passes through cleanly.
    m = Mediator(; decreasing=Branch([Linear("y", 0.0, 1.0)], 0.0; kind=:sum),
                   increasing=Branch([Linear("x", 0.0, 1.0)], 1.0; kind=:sum), base_value=0.0)
    b = BehaviorRule("test", m)
    xs, ys, zs = _doseResponse2D(b; vary=("x","y"),
                                 signal_ranges=Dict("x"=>(0.0,1.0),"y"=>(0.0,1.0)),
                                 n=11)
    @test size(zs) == (11, 11)
    # At x=1, y=0: D=0, U=1; decreasing_dominant → 0·0 + 1·(0·0 + 1·1) = 1
    @test zs[findfirst(==(0.0), ys), findfirst(==(1.0), xs)] ≈ 1.0
    # At y=1: D=1 → 1·0 + 0·… = 0
    @test zs[findfirst(==(1.0), ys), findfirst(==(0.0), xs)] ≈ 0.0
end

@testset "Recipe — errors on bad vary" begin
    rulesets = readRules(_FIXTURE)
    b = rulesets[1].rules[1]
    @test_throws ArgumentError _doseResponse1D(b; vary="not_a_signal")
    @test_throws ArgumentError _doseResponse2D(b; vary=("time","time"))
end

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
