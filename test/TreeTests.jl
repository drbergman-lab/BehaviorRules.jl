using BehaviorRules, Test

@testset "tree constructors" begin
    @test Hill("oxygen", 10, 2).input == RawSignal("oxygen", false)
    @test isIncreasing(Linear("x", 0, 1; increasing=false)) == false
    @test Linear("x", 2, 6).inverse_range === inverseRange(2, 6) === 0.25
    #! the half-max is kept as given; what the formula uses is its distance from the reference
    @test Hill("x", 3, 2).half_max === Hill("x", 3, 2).half_max_distance === 3.0
    referenced = Hill(Reference("x", 0.1), 0.3, 2)
    @test referenced.half_max === 0.3 && referenced.half_max_distance === 0.3 - 0.1
    below = PartialHill(Reference("x", 5; increasing=false), 3, 1)
    @test below.half_max === 3.0 && below.half_max_distance === 2.0
    #! it must lie on the side of the reference that the direction names
    @test_throws ArgumentError Hill(Reference("x", 5), 3, 2)
    @test_throws ArgumentError Hill(Reference("x", 5; increasing=false), 7, 2)
    @test isIncreasing(Reference("x", 2)) && !isIncreasing(Heaviside("x", 2; increasing=false))
    @test_throws ArgumentError RawSignal(" ")
    @test_throws ArgumentError ConstantSignal(NaN)
    @test_throws ArgumentError Hill("x", -1, 2)
    @test_throws ArgumentError PartialHill("x", 1, 0)
    @test_throws ArgumentError Linear("x", 2, 1)
    @test_throws ArgumentError Heaviside("x", Inf)
    @test_throws ArgumentError Reference("x", NaN)

    #! closed sets are stored as canonical Symbols, whatever the spelling
    @test aggregatorType(Aggregator(["x"]; kind="Geometric Mean")) === :geometric_mean
    @test aggregatorType(Aggregator()) === :multivariate_hill
    @test mediatorType(Mediator(; kind="increasing dominant")) === :increasing_dominant
    @test mediatorType(Mediator()) === :decreasing_dominant
    @test ruleType(BehaviorRule("b", Mediator(); type="Accumulator")) === :accumulator
    @test Rules().dead_cells === :drop
    @test Rules(BehaviorRuleset[]; dead_cells="Zero Response").dead_cells === :zero_response
    @test_throws ArgumentError Aggregator(["x"]; kind=:bogus)
    @test_throws ArgumentError Mediator(; kind="bogus")
    @test_throws ArgumentError BehaviorRule("b", Mediator(); type=:bogus)
    @test_throws ArgumentError Rules(BehaviorRuleset[]; dead_cells=:bogus)

    #! the response limits and the behavior endpoints
    @test_throws ArgumentError Mediator(; decreasing=Branch(["x"], 2.0), base_value=1.0)
    @test_throws ArgumentError Mediator(; increasing=Branch(["x"], 0.0), base_value=1.0)
    @test_throws ArgumentError Branch(["x"], Inf)
    @test_throws ArgumentError BehaviorRule("b", Mediator(); behavior_saturation=1.0)
    @test_throws ArgumentError BehaviorRule("b", Mediator(); type=:accumulator, behavior_base=2.0, behavior_saturation=1.0)
    @test_throws ArgumentError BehaviorRule("", Mediator())
    @test_throws ArgumentError BehaviorRuleset("", BehaviorRule[])

    #! equal rules are equal trees
    make() = Rules([BehaviorRuleset("c", [BehaviorRule("b", Mediator(; increasing=Branch([Hill("x", 1, 2)], 2.0), base_value=1.0))])])
    @test make() == make()
    @test hash(make()) == hash(make())
    @test Hill("x", 1, 2) != PartialHill("x", 1, 2)
    @test Hill("x", 1, 2) != Hill("x", 1, 3)
end

@testset "validateRules and profiles" begin
    kinds(issues) = [(i.severity, i.kind) for i in issues]
    plain = BehaviorRule("b", Mediator(; increasing=Branch([Hill("x", 1, 2), Reference("y", 1)], 2.0), base_value=1.0))
    @test isempty(validateRules(Rules([BehaviorRuleset("c", [plain])])))
    @test isempty(validateRules(Rules([BehaviorRuleset("c", [plain])]; dead_cells=:zero_response); profile=PHYSICELL_PROFILE))
    @test kinds(validateRules(Rules([BehaviorRuleset("c", [plain])]); profile=PHYSICELL_PROFILE)) == [(:error, :unsupported)]

    @test kinds(validateRules(BehaviorRule("b", Mediator()))) == [(:warning, :no_signals)]
    duplicated = Rules([BehaviorRuleset("c", [plain, plain]), BehaviorRuleset("c", BehaviorRule[])])
    @test count(i -> i.severity == :error, validateRules(duplicated)) == 2

    hollow = BehaviorRule("b", Mediator(; increasing=Branch(["x", Aggregator()]), base_value=1.0))
    @test kinds(validateRules(hollow)) == [(:warning, :no_signals)]

    #! a mediator as an input needs its own base value
    nested(base) = BehaviorRule("b", Mediator(; increasing=Branch([Mediator(; increasing=Branch(["x"]), base_value=base)]), base_value=1.0))
    @test isempty(validateRules(nested(0.5)))
    @test kinds(validateRules(nested(nothing))) == [(:error, :missing)]

    composed = BehaviorRule("b", Mediator(; increasing=Branch([Linear(Hill("x", 1, 2), 0, 1), ConstantSignal(1), Hill(Reference("y", 1), 2, 2)]), base_value=1.0))
    @test isempty(validateRules(composed))
    @test length(validateRules(composed; profile=PHYSICELL_PROFILE)) == 2
    strict = RuleProfile(; name="strict", aggregators=["sum"], mediators=["neutral"], behavior_types=["accumulator"], references=false,
                         nesting=false, signal_types=["linear"], signal_name=(==("x")), behavior_name=(==("a")))
    issues = validateRules(nested(0.5); profile=strict)
    @test all(i -> i.kind == :unsupported && occursin("strict profile", i.message), issues)
    @test length(issues) == 8
    @test length(validateRules(BehaviorRule("a", Mediator(; kind=:neutral, increasing=Branch([Reference("x", 1), Hill(Reference("x", 1), 2, 1)]; kind=:sum), base_value=0.0);
                                            type=:accumulator, behavior_saturation=1); profile=strict)) == 4

    #! rates that look unintended are warnings
    rate = BehaviorRule("b", Mediator(; decreasing=Branch(["x"], 0.1), increasing=Branch(["y"], 0.5), base_value=0.2); type=:accumulator)
    @test kinds(validateRules(rate)) == fill((:warning, :unusual), 3)
    @test kinds(validateRules(BehaviorRule("b", Mediator(; increasing=Branch(["y"], 0.5)); type=:attenuator, behavior_saturation=0))) == [(:warning, :unusual)]
end

@testset "Rules as the list of its rulesets" begin
    rules = Rules([BehaviorRuleset("a"), BehaviorRuleset("b")])
    @test length(rules) == 2
    @test rules[1].cell_type == "a" && rules[end].cell_type == "b"
    @test [ruleset.cell_type for ruleset in rules] == ["a", "b"]
    @test eltype(rules) == BehaviorRuleset
    @test collect(keys(rules)) == [1, 2]
    @test rules[begin] === rules[1] && firstindex(rules) == 1 && lastindex(rules) == 2
    @test first(iterate(rules)) === rules[1] && isnothing(iterate(rules, 3))
    @test rules[1:2] == rules.rulesets
end
