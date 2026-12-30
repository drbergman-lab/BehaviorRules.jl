using BehaviorRules, Test

@testset "canonical names" begin
    for name in ("heaviside", "Heaviside", "step", "Step", "switch", "Switch", "SWITCH")
        @test canonicalSignalType(name) == "heaviside"
    end
    for name in ("partial_hill", "partialhill", "partial hill", "PartialHill", "Partial-Hill")
        @test canonicalSignalType(name) == "partial_hill"
    end
    for name in ("hill", "linear", "identity", "mediator", "aggregator")
        @test canonicalSignalType(uppercasefirst(name)) == name
    end
    for name in ("", "stepp", "heavy", "sum")
        @test isnothing(canonicalSignalType(name))
    end

    @test canonicalAggregator("Geometric Mean") == "geometric_mean"
    @test isnothing(canonicalAggregator("average"))
    @test canonicalMediator("Increasing Dominant") == "increasing_dominant"
    @test isnothing(canonicalMediator("dominant"))
    @test canonicalBehaviorType("Accumulator") == "accumulator"
    @test isnothing(canonicalBehaviorType("accumulate"))
    @test canonicalDirection(" Decreasing ") == "decreasing"
    @test isnothing(canonicalDirection("decreases"))
    @test canonicalResponse(" Increases ") == "increases"
    @test canonicalResponse("DECREASES") == "decreases"
    for name in ("", "decrease", "increasing", "increases (hill)")
        @test isnothing(canonicalResponse(name))
    end

    @test signalTypeNames("Step") == ("heaviside", "step", "switch")
    @test signalTypeNames("hill") == ("hill",)
    @test_throws ArgumentError signalTypeNames("bogus")
end

@testset "elementNames" begin
    @test elementNames("step") == elementNames("heaviside")
    @test elementNames("PartialHill") == elementNames("hill")
    @test elementNames("decreasing_signals") == elementNames("aggregator")
    @test "behavior_saturation" in elementNames("behavior").optional
    @test_throws ArgumentError elementNames("bogus")
end

@testset "lists of names" begin
    @test all(name -> canonicalSignalType(name) == name, signalTypes())
    @test all(name -> canonicalAggregator(name) == name, aggregators())
    @test all(name -> canonicalMediator(name) == name, mediators())
    @test all(name -> canonicalBehaviorType(name) == name, behaviorTypes())
    @test all(name -> canonicalDirection(name) == name, directions())
    @test signalTypes() == (elementarySignalTypes()..., "constant", compositeSignalTypes()...)
    @test compositeSignalTypes() == ("mediator", "aggregator")
    @test first(elementarySignalTypes()) == "partial_hill"
    @test first(directions()) == "increasing"
    @test first(aggregators()) == "multivariate_hill"
    @test first(mediators()) == "decreasing_dominant"
    @test first(behaviorTypes()) == "setter"
end
