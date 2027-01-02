using BehaviorRules, Test

@testset "printing a rule" begin
    rule = BehaviorRule("cycle entry", Mediator(;
        decreasing=Branch([PartialHill("pressure", 0.5, 4)], 0),
        increasing=Branch([PartialHill(Reference("oxygen", 5), 21.5, 4),
                           Linear(RawSignal("damage", true), 0.0035, 1; increasing=false)], 3)))
    @test string(rule) == """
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
    @test repr(MIME("text/plain"), rule) == string(rule)
    #! the readers of a bound rule do not show
    @test string(bindRule(rule, name -> (cell -> cell[Symbol(name)]))) == string(rule)

    #! every other form of signal
    nested = Aggregator([RawSignal("a", true), ConstantSignal(2)]; kind=:sum)
    inner = Mediator(; increasing=Branch([Heaviside("g", 10)], 2), base_value=0)
    s = string(BehaviorRule("b", Mediator(; increasing=Branch([Hill(nested, 1, 2), nested, inner, Hill("x", 0.1 + 0.2, 2), Reference("y", 1e6; increasing=false)]))))
    for part in ("= (base ≤ base ≤ base) ", "[1] Hill on the signal below with γ=1 and n=2:", "[2] sum aggregator with 2 signals:",
                 "#            [1] a [applies to dead] ", "[2] Constant (2) ", "[3] decreasing_dominant mediator (min ≤ base ≤ max) = (0 ≤ 0 ≤ 2)",
                 "[1] increasing g with threshold at 10", "[4] Hill on x with γ=0.3 and n=2", "[5] decreasing y from 1e6")
        @test occursin(part, s)
    end
    @test allequal(length.(split(s, '\n')[2:end]))

    @test occursin("(2 ≤ 2 ≤ 2) with no signals", string(BehaviorRule("b", Mediator(; base_value=2))))
    rate(; kwargs...) = first(split(string(BehaviorRule("b", Mediator(); type=:accumulator, behavior_saturation=9, kwargs...)), '\n'))
    #! the base of a rate is 0, not the simulator's value
    for (type, saturation) in ((:accumulator, 9), (:attenuator, -9))
        @test occursin("= (0 ≤ 0 ≤ 3) ", string(BehaviorRule("b", Mediator(; increasing=Branch(["x"], 3)); type, behavior_saturation=saturation)))
        @test occursin("= (0.5 ≤ 0.5 ≤ 3) ", string(BehaviorRule("b", Mediator(; increasing=Branch(["x"], 3), base_value=0.5); type, behavior_saturation=saturation)))
    end
    @test rate() == "Accumulator of b from base to 9:"
    @test rate(; behavior_base=4) == "Accumulator of b from 4 to 9:"
end

@testset "printing the rules of a cell type and of a file" begin
    a, b = BehaviorRule("a", Mediator(; base_value=1)), BehaviorRule("b", Mediator(; increasing=Branch(["x"], 2)))
    boxed(rule) = "  " * replace(string(rule), "\n" => "\n  ")
    tumor, immune = BehaviorRuleset("tumor", [a, b]), BehaviorRuleset("immune", [a])
    @test string(tumor) == "Rules for tumor:\n$(boxed(a))\n\n$(boxed(b))"
    @test string(Rules([tumor, immune])) == "$tumor\n\n$immune"
    @test repr(MIME("text/plain"), Rules([tumor])) == string(tumor)
    @test string(BehaviorRuleset("tumor")) == "Rules for tumor: none"
    @test string(Rules()) == "No rules"
end
