using BehaviorRules, Test

@testset "Hill responses" begin
    for n in (1, 2, 3, 4.0, 1.5)
        for s in (0.1, 0.5, 2.0, 40.0)
            x = (s / 0.5)^n
            @test partialHillResponse(s, 0.5, n) ≈ x
            @test hillResponse(s, 0.5, n) ≈ x / (1 + x)
        end
        # signals at or below zero, including with half_max = 0
        for s in (-Inf, -3.0, -1e-300, -0.0, 0.0, 0), half_max in (0.5, 0.0)
            @test partialHillResponse(s, half_max, n) === 0.0
            @test hillResponse(s, half_max, n) === 0.0
        end
        # too large to represent
        @test partialHillResponse(Inf, 0.5, n) == Inf
        @test hillResponse(Inf, 0.5, n) == 1.0
        @test hillResponse(1e300, 1e-10, n) == 1.0
        # positive signal with half_max = 0
        @test partialHillResponse(1.0, 0.0, n) == Inf
        @test hillResponse(1.0, 0.0, n) == 1.0
        # undefined signal
        @test isnan(partialHillResponse(NaN, 0.5, n))
        @test isnan(hillResponse(NaN, 0.5, n))
    end
    @test saturatingResponse(0.0) == 0.0
    @test saturatingResponse(3) == 0.75
    @test saturatingResponse(1e308) == 1.0
    @test saturatingResponse(Inf) == 1.0
    @test isnan(saturatingResponse(NaN))
    # other number types keep their precision
    @test partialHillResponse(big"0.1", big"0.3", 2) isa BigFloat
    @test (@inferred hillResponse(1, 2, 3)) isa Float64
    @test (@inferred hillResponse(1.0, 2.0, 1.5)) isa Float64
end

@testset "linear and Heaviside responses" begin
    @test linearResponse.((5.0, 10.0, 12.5, 20.0, 25.0), 10.0, 20.0) == (0.0, 0.0, 0.25, 1.0, 1.0)
    @test linearResponse.((5.0, 10.0, 12.5, 20.0, 25.0), 10.0, 20.0; increasing=false) == (1.0, 1.0, 0.75, 0.0, 0.0)
    @test linearResponse(Inf, 10.0, 20.0) == 1.0
    @test isnan(linearResponse(NaN, 10.0, 20.0))
    @test heavisideResponse.((0.9, 1.0, 1.1), 1.0) == (0.0, 1.0, 1.0)
    @test heavisideResponse.((0.9, 1.0, 1.1), 1.0; increasing=false) == (1.0, 1.0, 0.0)
    @test heavisideResponse(NaN, 1.0) == heavisideResponse(NaN, 1.0; increasing=false) == 0.0
end

@testset "linear response with a stored inverse range" begin
    @test inverseRange(10.0, 20.0) == 0.1
    @test inverseRange(1, 3) === 0.5
    # every method gives the same bits; the far end is 1 to within one ulp
    for (lo, hi) in ((10.0, 20.0), (0.0, 3.0), (-7.3, 0.1), (1e-3, 1e5), (0.1, 0.7), (1, 4))
        inverse_range = inverseRange(lo, hi)
        for (direction, increasing) in ((Val(:increasing), true), (Val(:decreasing), false))
            for s in (lo - 1, lo, lo + (hi - lo) / 3, (lo + hi) / 2, prevfloat(float(hi)), hi, hi + 1, -Inf, Inf)
                r = linearResponse(direction, s, lo, hi, inverse_range)
                @test r === linearResponse(direction, s, lo, hi) === linearResponse(s, lo, hi; increasing=increasing)
                @test 0 <= r <= 1
            end
            @test prevfloat(1.0) <= linearResponse(direction, increasing ? hi : lo, lo, hi, inverse_range) <= 1.0
            @test linearResponse(direction, increasing ? lo : hi, lo, hi, inverse_range) === 0.0
        end
    end
    @test_throws MethodError linearResponse(Val(:sideways), 1.0, 0.0, 2.0)
end

@testset "referenceDifference" begin
    @test referenceDifference.((1.0, 2.0, 5.0), 2.0) == (0.0, 0.0, 3.0)
    @test referenceDifference.((1.0, 2.0, 5.0), 2.0; increasing=false) == (1.0, 0.0, 0.0)
end

@testset "direction by dispatch" begin
    for (direction, increasing) in ((Val(:increasing), true), (Val(:decreasing), false)), s in (0.9, 1.0, 1.1, NaN, Inf, -Inf)
        @test heavisideResponse(direction, s, 1.0) === heavisideResponse(s, 1.0; increasing=increasing)
        @test referenceDifference(direction, s, 1.0) === referenceDifference(s, 1.0; increasing=increasing)
    end
    @test_throws MethodError heavisideResponse(Val(:sideways), 1.0, 0.0)
    @test_throws MethodError referenceDifference(Val(:sideways), 1.0, 0.0)
end

@testset "aggregateResponse" begin
    xs = [4.0, 1.0, 2.0]
    expected = Dict("multivariate_hill" => 7 / 8, "sum" => 7.0, "product" => 8.0, "mean" => 7 / 3, "min" => 1.0,
                    "max" => 4.0, "median" => 2.0, "geometric_mean" => 2.0, "first" => 4.0)
    @test issetequal(keys(expected), filter(!=("custom"), BehaviorRules._AGGREGATORS))
    for (name, value) in expected
        @test aggregateResponse(name, xs) ≈ value
        @test aggregateResponse(uppercase(replace(name, "_" => " ")), Tuple(xs)) ≈ value
        @test aggregateResponse(Val(Symbol(name)), xs) ≈ value
        @test aggregateResponse(name, Float64[]) == 0.0
    end
    @test aggregateResponse("multivariate_hill", (1.0, Inf)) == 1.0
    @test aggregateResponse("multivariate_hill", (1e308, 1e308)) == 1.0
    #! the result is clamped to [0, 1]; the values are the caller's to clamp
    @test aggregateResponse("multivariate_hill", (-0.5,)) == 0.0
    @test aggregateResponse("multivariate_hill", (-1.0,)) == 0.0
    @test aggregateResponse("multivariate_hill", (-2.0,)) == 1.0
    @test aggregateResponse("multivariate_hill", (-0.5, 1.5)) == 0.5
    @test_throws UnsupportedRuleError aggregateResponse("custom", xs)
    @test_throws ArgumentError aggregateResponse("average", xs)
end

@testset "geometric mean" begin
    geometricMean(xs...) = aggregateResponse(Val(:geometric_mean), xs)
    #! in range even where the product of the values is not
    @test geometricMean(1e200, 1e200) ≈ 1e200
    @test geometricMean(1e-200, 1e-200) ≈ 1e-200
    @test geometricMean(1e200, 1e-200) ≈ 1.0
    @test geometricMean(fill(1e-20, 40)...) ≈ 1e-20
    @test geometricMean(2, 8) ≈ 4.0
    #! a zero gives zero, whatever the other values
    @test geometricMean(0.0) == geometricMean(0.0, 5.0) == geometricMean(5.0, 0.0, 1e200) == 0.0
    @test geometricMean(Inf, 1.0) == Inf
    @test isnan(geometricMean(NaN, 1.0))
    @test isnan(geometricMean(0.0, Inf))
    for xs in ((-4.0,), (-4.0, -1.0), (-4.0, 1.0), (-4.0, 0.0))
        @test_throws DomainError geometricMean(xs...)
    end
    allocations(xs) = (aggregateResponse(Val(:geometric_mean), xs); @allocated aggregateResponse(Val(:geometric_mean), xs))
    @test allocations((1.0, 2.0, 4.0)) == 0
    @test allocations(ntuple(float, 40)) == 0
end

@testset "mediateResponse" begin
    D, U, b_min, b_base, b_max = 0.5, 0.25, 0.0, 1.0, 5.0
    @test mediateResponse("decreasing dominant", D, U, b_min, b_base, b_max) ≈ 0.5 * 0.0 + 0.5 * 2.0
    @test mediateResponse("increasing_dominant", D, U, b_min, b_base, b_max) ≈ 0.25 * 5.0 + 0.75 * 0.5
    @test mediateResponse(Val(:neutral), D, U, b_min, b_base, b_max) ≈ 1.0 - 0.5 + 1.0
    @test_throws UnsupportedRuleError mediateResponse("custom", D, U, b_min, b_base, b_max)
    @test_throws ArgumentError mediateResponse("dominant", D, U, b_min, b_base, b_max)
end

# top-level functions, so that the measurement does not include boxing a result held in an untyped local
_aggregate(xs) = aggregateResponse(Val(:multivariate_hill), xs)
_mediate(D, U) = mediateResponse(Val(:decreasing_dominant), D, U, 0.0, 1.0, 5.0)
_linear(s, inverse_range) = linearResponse(Val(:decreasing), s, 10.0, 20.0, inverse_range)
_aggregateAllocations(xs) = @allocated _aggregate(xs)
_linearAllocations(s, inverse_range) = @allocated _linear(s, inverse_range)
_mediateAllocations(D, U) = @allocated _mediate(D, U)

@testset "formulas do not allocate" begin
    xs = (4.0, 1.0, 2.0)
    _aggregateAllocations(xs); _mediateAllocations(0.5, 0.25)
    @test _aggregateAllocations(xs) == 0
    @test _mediateAllocations(0.5, 0.25) == 0
    _linearAllocations(12.5, 0.1)
    @test _linearAllocations(12.5, 0.1) == 0
end
