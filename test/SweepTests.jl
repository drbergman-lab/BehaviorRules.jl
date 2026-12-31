using BehaviorRules, Test
using BehaviorRules: _sweep1D, _sweep2D, elementarySignals, suggestSignalRange

const _FIXTURE = joinpath(@__DIR__, "assets", "extended_cell_rules.xml")

@testset "_sweep1D — tent shape" begin
    rulesets = readRules(_FIXTURE)
    by = Dict(rs.cell_type => rs for rs in rulesets)
    b = by["tent"].rules[1]
    xs, ys = _sweep1D(b; vary="time",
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

@testset "_sweep1D — defaults to suggested range and midpoints for fixed" begin
    rulesets = readRules(_FIXTURE)
    by = Dict(rs.cell_type => rs for rs in rulesets)
    b = by["increasing_partial_hill"].rules[1]
    xs, ys = _sweep1D(b; vary="time", n=50, b_base=0.0)
    @test issorted(xs)
    @test all(0 .≤ ys .≤ 1.0 + 1e-9)
end

@testset "_sweep1D — multi-occurrence range aggregation (tent)" begin
    # tent has two `time` Linear signals — increasing on (10,20) and on (40,50).
    # The default range should span both, and the lower bound should be ≥ 0.
    rulesets = readRules(_FIXTURE)
    by = Dict(rs.cell_type => rs for rs in rulesets)
    b = by["tent"].rules[1]
    xs, _ = _sweep1D(b; vary="time", n=20)
    @test xs[1]   ≥ 0
    @test xs[1]   < 10                # below the first linear's signal_min
    @test xs[end] > 50                # past the second linear's signal_max
end

@testset "_sweep2D — sanity over a hand-built behavior" begin
    # Two distinct raw signals 'x' (increasing) and 'y' (increasing); use
    # 'sum' aggregators so a single signal passes through cleanly.
    m = Mediator(; decreasing=Branch([Linear("y", 0.0, 1.0)], 0.0; kind=:sum),
                   increasing=Branch([Linear("x", 0.0, 1.0)], 1.0; kind=:sum), base_value=0.0)
    b = BehaviorRule("test", m)
    xs, ys, zs = _sweep2D(b; vary=("x","y"),
                          signal_ranges=Dict("x"=>(0.0,1.0),"y"=>(0.0,1.0)),
                          n=11)
    @test size(zs) == (11, 11)
    # At x=1, y=0: D=0, U=1; decreasing_dominant → 0·0 + 1·(0·0 + 1·1) = 1
    @test zs[findfirst(==(0.0), ys), findfirst(==(1.0), xs)] ≈ 1.0
    # At y=1: D=1 → 1·0 + 0·… = 0
    @test zs[findfirst(==(1.0), ys), findfirst(==(0.0), xs)] ≈ 0.0
end

@testset "sweeps — errors on bad vary" begin
    rulesets = readRules(_FIXTURE)
    b = rulesets[1].rules[1]
    @test_throws ArgumentError _sweep1D(b; vary="not_a_signal")
    @test_throws ArgumentError _sweep2D(b; vary=("time","time"))
end

@testset "elementarySignals and suggestSignalRange" begin
    rulesets = readRules(_FIXTURE)
    by_name = Dict(rs.cell_type => rs for rs in rulesets)

    b_tent = by_name["tent"].rules[1]
    es = elementarySignals(b_tent)
    @test length(es) == 2
    @test all(s -> s.raw.name == "time", es)

    s = es[1]
    lo, hi = suggestSignalRange(s)
    @test lo < hi
end

@testset "suggestSignalRange — each transformer" begin
    range(signal) = suggestSignalRange(BehaviorRules._elementary(signal))
    @test range(PartialHill("x", 2, 4)) == (0.0, 6.0)
    @test range(Hill(Reference("x", 5), 7, 4)) == (5.0, 11.0)
    @test range(Hill(Reference("x", 5; increasing=false), 4, 4)) == (2.0, 5.0)
    @test range(Linear("x", 0, 10)) == (-2.0, 12.0)
    @test range(Heaviside("x", 3)) == (2.0, 4.0)
    @test range(RawSignal("x")) == (0.0, 1.0)
    @test range(Reference("x", 5)) == (5.0, 6.0)
end
