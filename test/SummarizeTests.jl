using BehaviorRules, Test

@testset "summarizeRules" begin
    path = joinpath(@__DIR__, "assets", "extended_cell_rules.xml")
    s = sprint(summarizeRules, path)
    @test occursin("cell_type: increasing_partial_hill", s)
    @test occursin("cell_type: accumulator", s)
    @test occursin("PartialHill(half_max=30.0", s)
    @test occursin("Linear(increasing", s)
    @test occursin("Heaviside(decreasing", s)
    @test occursin("mediator: custom", s)
    @test occursin("aggregator=custom", s)
    @test occursin("reference=decreasing from 60.0", s)
    @test occursin("behavior_saturation=1.0", s)
    #! rules already read give the same summary, whichever way they are held
    rules = readRules(path)
    @test sprint(summarizeRules, rules) == sprint(summarizeRules, rules.rulesets) == s

    #! what is not one transformer of one named signal: a constant, a nested aggregator, a transformer of a signal
    nested = Aggregator([RawSignal("a", true), ConstantSignal(2.0)]; kind=:sum)
    rule = BehaviorRule("b", Mediator(; increasing=Branch([Hill(nested, 1, 2), nested], 1.0), base_value=0.5))
    s = sprint(summarizeRules, Rules([BehaviorRuleset("c", [rule])]))
    @test occursin("mediator: decreasing_dominant  [base_value=0.5]", s)
    @test occursin("Hill(half_max=1.0, hill_power=2.0) of", s)
    @test occursin("nested aggregator  [aggregator=sum]", s)
    @test occursin("constant 2.0  [applies_to_dead=false]", s)
    @test occursin("signal \"a\": Identity  [applies_to_dead=true]", s)

    #! one rule: the lines under its cell type, without their indentation
    summary = sprint(summarizeRules, rule)
    @test startswith(summary, "behavior \"b\"  [setter]\n  mediator: ")
    @test "cell_type: c\n" * replace(summary, r"^(?=.)"m => "  ") == s
    #! with no io, to stdout
    mktemp() do path, io
        redirect_stdout(() -> summarizeRules(rule), io)
        close(io)
        @test read(path, String) == summary
    end
    #! the readers of a bound rule do not show
    @test sprint(summarizeRules, bindRule(rule, name -> (cell -> cell[Symbol(name)]))) == summary
    for ruleset in rules.rulesets, rule in ruleset.rules
        bound = bindRule(rule, name -> (cell -> 0.0); custom_aggregator=sum, custom_mediator=(D, U, b_min, b_base, b_max) -> b_base)
        @test sprint(summarizeRules, bound) == sprint(summarizeRules, rule)
    end
end
