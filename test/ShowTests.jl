using BehaviorRules, Test

_full(x) = repr(MIME("text/plain"), x)

@testset "printing a rule" begin
    rule = BehaviorRule("cycle entry", Mediator(;
        decreasing=Branch([PartialHill("pressure", 0.5, 4)], 0),
        increasing=Branch([PartialHill(Reference("oxygen", 5), 21.5, 4),
                           Linear(RawSignal("damage", true), 0.0035, 1; increasing=false)], 3)))
    @test _full(rule) == """
    Setter of cycle entry:
    #########################################################################
    #  decreasing_dominant mediator (min ≤ base ≤ max) = (0 ≤ base ≤ 3)     #
    #  ----------------------------------------------------------------     #
    #  > Decreasing signal                                                  #
    #  multivariate_hill aggregator with 1 signal:                          #
    #    [1] Partial Hill on pressure with γ=0.5 and n=4                    #
    #                                                                       #
    #  > Increasing signals                                                 #
    #  multivariate_hill aggregator with 2 signals:                         #
    #    [1] Partial Hill on increasing oxygen from 5 with γ=16.5 and n=4   #
    #    [2] decreasing damage linearly from 0.0035 to 1 [applies to dead]  #
    #########################################################################"""
    #! the readers of a bound rule do not show
    @test _full(bindRule(rule, name -> (cell -> cell[Symbol(name)]))) == _full(rule)

    #! every other form of signal
    nested = Aggregator([RawSignal("a", true), ConstantSignal(2)]; kind=:sum)
    inner = Mediator(; increasing=Branch([Heaviside("g", 10)], 2), base_value=0)
    s = _full(BehaviorRule("b", Mediator(; increasing=Branch([Hill(nested, 1, 2), nested, inner, Hill("x", 0.1 + 0.2, 2), Reference("y", 1e6; increasing=false)]))))
    for part in ("= (base ≤ base ≤ base) ", "[1] Hill on the signal below with γ=1 and n=2:", "[2] sum aggregator with 2 signals:",
                 "#            [1] a [applies to dead] ", "[2] Constant (2) ", "[3] decreasing_dominant mediator (min ≤ base ≤ max) = (0 ≤ 0 ≤ 2)",
                 "[1] increasing g with threshold at 10", "[4] Hill on x with γ=0.3 and n=2", "[5] decreasing y from 1e6")
        @test occursin(part, s)
    end
    @test allequal(length.(split(s, '\n')[2:end]))

    @test occursin("(2 ≤ 2 ≤ 2) with no signals", _full(BehaviorRule("b", Mediator(; base_value=2))))
    rate(; kwargs...) = first(split(_full(BehaviorRule("b", Mediator(); type=:accumulator, behavior_saturation=9, kwargs...)), '\n'))
    #! the base of a rate is 0, not the simulator's value
    for (type, saturation) in ((:accumulator, 9), (:attenuator, -9))
        @test occursin("= (0 ≤ 0 ≤ 3) ", _full(BehaviorRule("b", Mediator(; increasing=Branch(["x"], 3)); type, behavior_saturation=saturation)))
        @test occursin("= (0.5 ≤ 0.5 ≤ 3) ", _full(BehaviorRule("b", Mediator(; increasing=Branch(["x"], 3), base_value=0.5); type, behavior_saturation=saturation)))
    end
    @test rate() == "Accumulator of b from base to 9:"
    @test rate(; behavior_base=4) == "Accumulator of b from 4 to 9:"
end

@testset "printing a rule with the simulator's base" begin
    full(rule, base) = repr(MIME("text/plain"), rule; context=:base => base)
    setter(; kwargs...) = BehaviorRule("b", Mediator(; increasing=Branch(["x"], 3), kwargs...))
    #! the base, and a max response that was omitted
    @test occursin("= (1.5 ≤ 1.5 ≤ 3) ", full(setter(), 1.5))
    @test occursin("= (0 ≤ 1 ≤ 1) ", full(BehaviorRule("b", Mediator(; decreasing=Branch(["x"], 0), increasing=Branch(["y"]))), 1))
    @test full(setter(), nothing) == _full(setter())
    #! a rule's own base value comes first
    @test full(setter(; base_value=2), 1) == _full(setter(; base_value=2))
    #! for a rate it is where the behavior starts, not the base of the mediator
    rate(; kwargs...) = BehaviorRule("b", Mediator(; increasing=Branch(["x"], 3)); type=:accumulator, behavior_saturation=9, kwargs...)
    @test startswith(full(rate(), 4), "Accumulator of b from 4 to 9:\n")
    @test occursin("= (0 ≤ 0 ≤ 3) ", full(rate(), 4))
    @test full(rate(; behavior_base=5), 4) == _full(rate(; behavior_base=5))
    #! it is the value of one behavior, so not for a list of rules, nor on one line
    ruleset = BehaviorRuleset("c", [setter()])
    @test full(ruleset, 1) == _full(ruleset)
    @test full(Rules([ruleset]), 1) == _full(Rules([ruleset]))
    @test repr(setter(); context=:base => 1) == repr(setter())
end

@testset "printing the rules of a cell type and of a file" begin
    a, b = BehaviorRule("a", Mediator(; base_value=1)), BehaviorRule("b", Mediator(; increasing=Branch(["x"], 2)))
    boxed(rule) = "  " * replace(_full(rule), "\n" => "\n  ")
    tumor, immune = BehaviorRuleset("tumor", [a, b]), BehaviorRuleset("immune", [a])
    @test _full(tumor) == "Rules for tumor:\n$(boxed(a))\n\n$(boxed(b))"
    @test _full(Rules([tumor, immune])) == "$(_full(tumor))\n\n$(_full(immune))"
    @test _full(Rules([tumor])) == _full(tumor)
    @test _full(BehaviorRuleset("tumor")) == "Rules for tumor: none"
    @test _full(Rules()) == "No rules"
end

@testset "printing rules on one line" begin
    rule = BehaviorRule("cycle entry", Mediator(; decreasing=Branch(["a"], 0), increasing=Branch(["b", "c"], 2)))
    rate = BehaviorRule("volume", Mediator(; increasing=Branch(["a"], 1)); type=:accumulator, behavior_saturation=2)
    @test string(rule) == repr(rule) == "BehaviorRule(\"cycle entry\", setter, 1 decreasing signal, 2 increasing signals)"
    @test string(rate) == "BehaviorRule(\"volume\", accumulator, 1 increasing signal)"
    @test string(BehaviorRule("b", Mediator())) == "BehaviorRule(\"b\", setter)"
    @test string(bindRule(rule, name -> identity)) == string(rule)
    tumor = BehaviorRuleset("tumor", [rule, rate])
    @test string(tumor) == "BehaviorRuleset(\"tumor\", 2 rules)"
    @test string(Rules([tumor, BehaviorRuleset("immune", [rule])])) == "Rules(2 cell types, 3 rules)"
    @test string(Rules([BehaviorRuleset("immune", [rule])])) == "Rules(1 cell type, 1 rule)"
    @test string(Rules()) == "Rules(0 cell types, 0 rules)"
end

@testset "printing the rules of a file" begin
    s = _full(readRules(joinpath(@__DIR__, "assets", "extended_cell_rules.xml")))
    for part in ("Rules for increasing_partial_hill:\n  Setter of ", "Rules for accumulator:\n  Accumulator of ", "Partial Hill on time with γ=30 and n=2",
                 "custom mediator", "custom aggregator", "decreasing time from 60", "linearly from", "with threshold at")
        @test occursin(part, s)
    end
end
