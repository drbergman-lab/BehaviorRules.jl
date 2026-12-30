using BehaviorRules, Test

@testset "evaluateSignal" begin
    values = Dict("x" => 3.0, "y" => 1.0)
    @test evaluateSignal(RawSignal("x"), values) == 3.0
    @test evaluateSignal(ConstantSignal(2), values) == 2.0
    @test evaluateSignal(Reference("x", 1), values) == 2.0
    @test evaluateSignal(Reference("x", 5; increasing=false), values) == 2.0
    @test evaluateSignal(Reference("x", 5), values) == 0.0
    @test evaluateSignal(PartialHill("x", 1.5, 2), values) == 4.0
    @test evaluateSignal(Hill("x", 3, 4), values) == 0.5
    @test evaluateSignal(Hill(Reference("x", 1), 3, 4), values) == 0.5
    @test evaluateSignal(Linear("x", 2, 6), values) == 0.25
    @test evaluateSignal(Linear("x", 2, 6; increasing=false), values) == 0.75
    @test evaluateSignal(Heaviside("x", 3), values) == 1.0
    @test evaluateSignal(Heaviside("x", 2; increasing=false), values) == 0.0
    @test evaluateSignal(Aggregator(["x", "y"]; kind=:sum), values) == 4.0
    @test evaluateSignal(Aggregator(["x", "y"]), values) == 0.8
    @test evaluateSignal(Aggregator(), values) == 0.0
    @test evaluateSignal(Linear(Aggregator(["x", "y"]; kind=:product), 0, 6), values) == 0.5
    @test evaluateSignal(Mediator(; increasing=Branch([Heaviside("x", 1)], 5.0; kind=:first), base_value=1.0), values) == 5.0
    @test evaluateSignal(RawSignal("x"), name -> name == "x" ? 7 : 0) === 7.0

    @test_throws MissingSignalError evaluateSignal(RawSignal("z"), values)
    @test occursin("'z'", sprint(showerror, MissingSignalError("z")))
    @test_throws UnsupportedRuleError evaluateSignal(Aggregator(["x"]; kind=:custom), values)
    @test_throws UnsupportedRuleError evaluateSignal(Mediator(; kind=:custom, base_value=1.0), values)
    @test_throws ArgumentError evaluateSignal(Mediator(), values)
    @test rawSignalNames(Aggregator([Hill("x", 1, 1), Linear(Aggregator(["y", "x", ConstantSignal(1)]), 0, 1)])) == ["x", "y"]
end

@testset "evaluateRule" begin
    values = Dict("up" => 1.0, "down" => 1.0)
    both(kind) = BehaviorRule("b", Mediator(; kind=kind, decreasing=Branch([Heaviside("down", 1)], 0.0; kind=:first), increasing=Branch([Heaviside("up", 1)], 5.0; kind=:first), base_value=1.0))
    @test evaluateRule(both(:decreasing_dominant), values) == 0.0
    @test evaluateRule(both(:increasing_dominant), values) == 5.0
    @test evaluateRule(both(:neutral), values) == 4.0

    #! an omitted base is the behavior's value for the cell type, and an omitted limit is the base
    inherits = BehaviorRule("b", Mediator(; decreasing=Branch([Heaviside("down", 1)]; kind=:first), increasing=Branch([Heaviside("up", 2)], 5.0; kind=:first)))
    @test evaluateRule(inherits, values; base=2.0) == 2.0
    @test evaluateRule(inherits, Dict("up" => 2.0, "down" => 0.0); base=2.0) == 5.0
    @test_throws ArgumentError evaluateRule(inherits, values)

    #! for a rate, an omitted base is no change
    rate = BehaviorRule("b", Mediator(; increasing=Branch([Heaviside("up", 1)], 0.5; kind=:first)); type=:accumulator, behavior_saturation=1)
    @test evaluateRule(rate, values) == 0.5
    @test evaluateRule(rate, Dict("up" => 0.0)) == 0.0
    @test rawSignalNames(Rules([BehaviorRuleset("c", [both(:neutral), rate])])) == ["down", "up"]
end

@testset "deadCellRule" begin
    alive(name) = Hill(RawSignal(name, false), 1, 2)
    dead(name) = Hill(RawSignal(name, true), 1, 2)
    inputs(rule, side) = collect(getfield(rule.mediator, side).aggregator.inputs)
    rule = BehaviorRule("b", Mediator(; decreasing=Branch([alive("a"), dead("d")], 0.0; kind=:sum), increasing=Branch([alive("b")], 2.0), base_value=1.0))

    dropped = deadCellRule(rule, :drop)
    @test inputs(dropped, :decreasing) == [dead("d")]
    @test isempty(inputs(dropped, :increasing))
    @test dropped.mediator.increasing.max_response == 2.0
    @test aggregatorType(dropped.mediator.decreasing.aggregator) === :sum

    zeroed = deadCellRule(rule, "zero_response")
    @test inputs(zeroed, :decreasing) == [ConstantSignal(0), dead("d")]
    @test inputs(zeroed, :increasing) == [ConstantSignal(0)]

    only_alive = BehaviorRule("b", Mediator(; increasing=Branch([alive("a")], 2.0), base_value=1.0))
    @test isnothing(deadCellRule(only_alive, :drop))
    @test evaluateRule(deadCellRule(only_alive, :zero_response), Dict{String,Float64}()) == 1.0
    @test isnothing(deadCellRule(BehaviorRule("b", Mediator()), :drop))
    @test deadCellRule(BehaviorRule("b", Mediator()), :zero_response) == BehaviorRule("b", Mediator())

    #! a signal applies only if every raw signal under it does, and a constant always does
    nested = BehaviorRule("b", Mediator(; increasing=Branch([
        Linear(Aggregator([RawSignal("a", false), RawSignal("d", true)]; kind=:sum), 0, 1),
        Linear(Aggregator([RawSignal("a", false)]), 0, 1),
        Mediator(; increasing=Branch([alive("a")]), base_value=0.5),
        ConstantSignal(3), Reference(RawSignal("d", true), 1)]), base_value=1.0))
    @test inputs(deadCellRule(nested, :drop), :increasing) ==
          [Linear(Aggregator([RawSignal("d", true)]; kind=:sum), 0, 1), ConstantSignal(3), Reference(RawSignal("d", true), 1)]
    kept = inputs(deadCellRule(nested, :zero_response), :increasing)
    @test length(kept) == 5
    @test kept[2] == Linear(Aggregator([ConstantSignal(0)]), 0, 1)
    @test deadCellRule(BehaviorRule("b", Mediator(; increasing=Branch([dead("d")]))), :drop).mediator.increasing.aggregator.inputs == (dead("d"),)
    #! every transformer is rebuilt around what is left of its input
    mixed = Aggregator([RawSignal("a", false), RawSignal("d", true)]; kind=:sum)
    left = Aggregator([RawSignal("d", true)]; kind=:sum)
    wrap(inner) = AbstractSignal[Reference(inner, 1), PartialHill(inner, 1, 2), Hill(inner, 1, 2), Linear(inner, 0, 1), Heaviside(inner, 1)]
    @test inputs(deadCellRule(BehaviorRule("b", Mediator(; increasing=Branch(wrap(mixed)))), :drop), :increasing) == wrap(left)
    @test_throws ArgumentError deadCellRule(rule, :bogus)
end
