using BehaviorRules, Test

@testset "validateElements" begin
    messages(issues) = [i.message for i in issues]
    @test isempty(validateElements("hill", ["half_max", "hill_power", "applies_to_dead", "reference"]))
    @test isempty(validateElements("behavior", (n for n in ("type", "increasing_signals"))))
    @test isempty(validateElements("increasing_signals", ["signal", "signal"]))

    issues = validateElements("Step", ["threshhold", "threshhold", "applies_to_dead"]; location="here")
    @test length(issues) == 2
    @test all(i -> i.where == "here", issues)
    @test [(i.severity, i.kind) for i in issues] == [(:warning, :unrecognized), (:error, :missing)]
    @test validateElements("Step", ["threshhold"]; unrecognized=:error)[1].severity == :error
    @test occursin("<threshhold>", issues[1].message)
    @test occursin("missing required <threshold>", issues[2].message)

    issue = only(validateElements("identity", ["type", "applies_to_dead"]))
    @test (issue.severity, issue.kind) == (:warning, :no_effect)
    for kind in ("behavior", "mediator")
        issue = only(validateElements(kind, ["base_value"]))
        @test (issue.severity, issue.kind) == (:warning, :no_signals)
        @test only(validateElements(kind, ["base_value"]; no_signals=:error)).severity == :error
    end
    for type in ("partial_hill", "hill", "linear", "heaviside", "identity", "constant")
        @test "applies_to_dead" in elementNames(type).optional
    end
    @test_throws ArgumentError validateElements("hill", String[]; unrecognized=:fatal)
    @test_throws ArgumentError validateElements("bogus", String[])
end

@testset "parameter checks" begin
    isok(issues) = isempty(issues)
    iserror(issues) = !isempty(issues) && all(i -> i.severity == :error, issues)

    @test isok(validateHillParameters(0.5, 4))
    for bad in (0.0, -1.0, NaN, Inf)
        @test iserror(validateHillParameters(bad, 4))
        @test iserror(validateHillParameters(0.5, bad))
        @test length(validateHillParameters(bad, bad)) == 2
    end
    @test isok(validateHillParameters(30, 2; reference=20))
    @test iserror(validateHillParameters(20, 2; reference=20))
    @test isok(validateHillParameters(0, 2; reference=20, increasing=false))
    @test iserror(validateHillParameters(30, 2; reference=20, increasing=false))

    @test isok(validateLinearParameters(1, 2))
    for (lo, hi) in ((2, 2), (3, 2), (NaN, 2), (1, Inf))
        @test iserror(validateLinearParameters(lo, hi))
    end
    for (lo, hi) in ((0.0, 5e-324), (-1e308, 1e308))   # inverse range is Inf, or the range overflows
        @test iserror(validateLinearParameters(lo, hi))
    end
    @test isok(validateHeavisideParameters(-3))
    @test iserror(validateHeavisideParameters(NaN))
    @test only(validateHeavisideParameters(Inf; location="here")).where == "here"

    for limits in ((0, 1, 2), (1, 1, 1), (nothing, 1, 2), (0, nothing, 2), (nothing, nothing, nothing))
        @test isok(validateResponseLimits(limits...))
    end
    for limits in ((2, 1, 3), (0, 1, 0.5), (2, nothing, 1), (0, NaN, 1))
        @test iserror(validateResponseLimits(limits...))
    end

    for (type, above, below) in (("accumulator", isok, iserror), ("Attenuator", iserror, isok))
        @test above(validateBehaviorEndpoints(type, 1, 2))
        @test below(validateBehaviorEndpoints(type, 2, 1))
        @test isok(validateBehaviorEndpoints(type, 1, 1))
        @test isok(validateBehaviorEndpoints(type, nothing, 1))
        @test iserror(validateBehaviorEndpoints(type, 1, NaN))
    end
    @test isok(validateBehaviorEndpoints("setter", nothing, nothing))
    @test iserror(validateBehaviorEndpoints("setter", nothing, 1))
    @test_throws ArgumentError validateBehaviorEndpoints("bogus", 1, 2)
end

@testset "throwOnError" begin
    warning = ValidationIssue(:warning, "", "benign")
    @test warning.kind == :invalid
    @test isnothing(throwOnError(ValidationIssue[]))
    @test isnothing(throwOnError([warning]))
    issues = [warning; validateHillParameters(-1, -2; location="signal 'x'")]
    err = try throwOnError(issues) catch e; e end
    @test err isa ArgumentError
    @test occursin("signal 'x': <half_max>", err.msg)
    @test occursin("<hill_power>", err.msg)
    @test !occursin("benign", err.msg)
end
