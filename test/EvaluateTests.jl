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

    left = deadCellRule(rule)
    @test inputs(left, :decreasing) == [dead("d")]
    @test isempty(inputs(left, :increasing))
    @test left.mediator.increasing.max_response == 2.0
    @test aggregatorType(left.mediator.decreasing.aggregator) === :sum
    #! only the signals that apply are read, and a side with none is 0
    @test evaluateRule(left, Dict("d" => 1.0)) == 0.5

    #! not a signal, rather than a signal of 0: the other input of a product or a mean is what counts
    for kind in (:product, :mean, :min)
        pair = BehaviorRule("b", Mediator(; increasing=Branch([alive("a"), dead("d")], 2.0; kind=kind), base_value=1.0))
        @test evaluateRule(deadCellRule(pair), Dict("d" => 1.0)) == 1.5
    end

    #! no rule is left without a signal that applies
    @test isnothing(deadCellRule(BehaviorRule("b", Mediator(; increasing=Branch([alive("a")], 2.0), base_value=1.0))))
    @test isnothing(deadCellRule(BehaviorRule("b", Mediator())))

    #! a constant is a signal of a dead cell only if it says so, like a raw signal
    withConstant(constant) = BehaviorRule("b", Mediator(; increasing=Branch([alive("a"), constant], 2.0; kind=:sum), base_value=1.0))
    @test isnothing(deadCellRule(withConstant(ConstantSignal(0.5))))
    @test inputs(deadCellRule(withConstant(ConstantSignal(0.5, true))), :increasing) == [ConstantSignal(0.5, true)]
    @test evaluateRule(deadCellRule(withConstant(ConstantSignal(0.5, true))), Dict{String,Float64}()) == 1.5
    @test isnothing(deadCellRule(BehaviorRule("b", Mediator(; increasing=Branch([ConstantSignal(0.5)], 2.0), base_value=1.0))))
    #! which changes nothing for a live cell
    @test evaluateRule(withConstant(ConstantSignal(0.5)), Dict("a" => 0.0)) == evaluateRule(withConstant(ConstantSignal(0.5, true)), Dict("a" => 0.0)) == 1.5

    #! an input is reduced to what applies inside it
    nested = BehaviorRule("b", Mediator(; increasing=Branch([
        Linear(Aggregator([RawSignal("a", false), RawSignal("d", true)]; kind=:sum), 0, 1),
        Linear(Aggregator([RawSignal("a", false)]), 0, 1),
        Mediator(; increasing=Branch([alive("a")]), base_value=0.5),
        ConstantSignal(3), ConstantSignal(4, true), Reference(RawSignal("d", true), 1)]), base_value=1.0))
    @test inputs(deadCellRule(nested), :increasing) ==
          [Linear(Aggregator([RawSignal("d", true)]; kind=:sum), 0, 1), ConstantSignal(4, true), Reference(RawSignal("d", true), 1)]
    @test deadCellRule(BehaviorRule("b", Mediator(; increasing=Branch([dead("d")])))).mediator.increasing.aggregator.inputs == (dead("d"),)
    #! every transformer is rebuilt around what is left of its input
    mixed = Aggregator([RawSignal("a", false), RawSignal("d", true)]; kind=:sum)
    reduced = Aggregator([RawSignal("d", true)]; kind=:sum)
    wrap(inner) = AbstractSignal[Reference(inner, 1), PartialHill(inner, 1, 2), Hill(inner, 1, 2), Linear(inner, 0, 1), Heaviside(inner, 1)]
    @test inputs(deadCellRule(BehaviorRule("b", Mediator(; increasing=Branch(wrap(mixed))))), :increasing) == wrap(reduced)
end
