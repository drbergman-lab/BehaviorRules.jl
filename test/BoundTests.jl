using BehaviorRules, Test
using Statistics: median
using FunctionWrappers: FunctionWrapper

# A stand-in for a simulator's cell: fields of several number types.
struct TestCell
    oxygen::Float64
    pressure::Float64
    damage::Float64
    contacts::Int
    dead::Bool
    ratio::Rational{Int}
end

const _CELL = TestCell(7.5, 0.4, 0.2, 3, false, 1 // 4)
const _CELL_VALUES = Dict(string(name) => Float64(getfield(_CELL, name)) for name in fieldnames(TestCell))

# One reading function per field, each returning that field's own type.
const _ACCESSORS = Dict("oxygen" => (cell -> cell.oxygen), "pressure" => (cell -> cell.pressure), "damage" => (cell -> cell.damage),
                        "contacts" => (cell -> cell.contacts), "dead" => (cell -> cell.dead), "ratio" => (cell -> cell.ratio))
cellAccessor(name) = get(_ACCESSORS, name, nothing)

# Evaluate in a function so that the measurement is of the call alone.
evaluateBound(bound, cell, base) = evaluateRule(bound, cell; base=base)
allocations(bound, cell, base) = (evaluateBound(bound, cell, base); @allocated evaluateBound(bound, cell, base))

function checkBound(rule; base=1.0)
    bound = bindRule(rule, cellAccessor)
    #! binding changes only the readers: same rule, same shape
    @test bound isa BehaviorRule{ruleType(rule)}
    @test isconcretetype(typeof(rule)) && isconcretetype(typeof(bound))
    @test rawSignalNames(bound) == rawSignalNames(rule)
    @test evaluateBound(bound, _CELL, base) ≈ evaluateRule(rule, _CELL_VALUES; base=base)
    @test (@inferred evaluateBound(bound, _CELL, base)) isa Float64
    @test allocations(bound, _CELL, base) == 0
    return bound
end

@testset "bound rules agree with the rule as read" begin
    transformers = [PartialHill("oxygen", 5, 2), Hill("pressure", 0.5, 4), Hill(Reference("oxygen", 2), 3, 2),
                    PartialHill(Reference("oxygen", 20; increasing=false), 6, 1.5), Linear("damage", 0, 1),
                    Linear("pressure", 0.1, 0.9; increasing=false), Heaviside("contacts", 2),
                    Heaviside("contacts", 2; increasing=false), RawSignal("ratio"), Reference("oxygen", 1),
                    ConstantSignal(0.3), RawSignal("dead", true)]
    for kind in aggregators()
        kind == "custom" && continue
        for mediator in ("decreasing_dominant", "increasing_dominant", "neutral")
            rule = BehaviorRule("b", Mediator(; kind=mediator, decreasing=Branch(transformers[1:5], 0.1; kind=kind),
                                               increasing=Branch(transformers[6:end], 4.0; kind=kind), base_value=1.5))
            checkBound(rule)
        end
    end
end

@testset "bound rules — direction is part of the type" begin
    up = bindRule(BehaviorRule("b", Mediator(; increasing=Branch([Linear("oxygen", 0, 10)], 2.0))), cellAccessor)
    down = bindRule(BehaviorRule("b", Mediator(; increasing=Branch([Linear("oxygen", 0, 10; increasing=false)], 2.0))), cellAccessor)
    @test typeof(up) != typeof(down)
    @test isconcretetype(typeof(up))
    linear = only(up.mediator.increasing.aggregator.inputs)
    @test linear isa Linear{:increasing} && isIncreasing(linear)
    @test linear.inverse_range == inverseRange(0, 10)
    @test only(down.mediator.increasing.aggregator.inputs) isa Linear{:decreasing}
    @test up.mediator isa Mediator{:decreasing_dominant}
    @test up.mediator.increasing.aggregator isa Aggregator{:multivariate_hill}
    #! the same holds as soon as a rule is made, before any binding
    @test Linear("oxygen", 0, 10; increasing=false) isa Linear{:decreasing,RawSignal{Nothing}}
    @test Heaviside("x", 1) isa Heaviside{:increasing} && Reference("x", 1; increasing=false) isa Reference{:decreasing}
    @test BehaviorRule("b", Mediator(; kind="neutral"); type="accumulator") isa BehaviorRule{:accumulator,<:Mediator{:neutral}}
end

@testset "bound rules — base and limits" begin
    signal = Heaviside("contacts", 2)
    #! no base value and no limits: all follow `base`
    open_rule = BehaviorRule("b", Mediator(; increasing=Branch([signal]; kind=:sum)))
    bound = checkBound(open_rule; base=2.5)
    @test evaluateRule(bound, _CELL; base=2.5) == 2.5
    @test evaluateRule(bound, _CELL; base=3) == 3.0
    @test_throws ArgumentError evaluateRule(bound, _CELL)
    #! a limit that is given is kept, whatever the base
    limited = checkBound(BehaviorRule("b", Mediator(; increasing=Branch([signal], 9.0; kind=:sum))); base=2.5)
    @test evaluateRule(limited, _CELL; base=2.5) == 9.0
    #! the rule's own base value wins over `base`
    own = checkBound(BehaviorRule("b", Mediator(; decreasing=Branch([signal], 0.0; kind=:sum), base_value=4.0)); base=2.5)
    @test evaluateRule(own, TestCell(0, 0, 0, 0, false, 0); base=2.5) == 4.0
    #! a rate without a base value starts from 0 and can be negative
    rate = BehaviorRule("b", Mediator(; decreasing=Branch([signal], -0.5; kind=:sum)); type=:accumulator)
    bound_rate = checkBound(rate; base=7.0)
    @test evaluateRule(bound_rate, _CELL; base=7.0) == -0.5
    @test evaluateRule(bound_rate, _CELL) == -0.5
    #! a rule with no signals holds its base
    @test evaluateRule(checkBound(BehaviorRule("b", Mediator()); base=6.0), _CELL; base=6.0) == 6.0
end

# As `evaluateBound` and `allocations`, for a step of a simulation.
advanceBound(bound, cell, current, dt, base) = advanceRule(bound, cell, current, dt; base=base)
advanceAllocations(bound, cell, current, dt, base) = (advanceBound(bound, cell, current, dt, base); @allocated advanceBound(bound, cell, current, dt, base))

@testset "bound rules — advancing a behavior" begin
    mediator = Mediator(; increasing=Branch([Hill("oxygen", 5, 2), RawSignal("damage", true)], 2.0))
    for kwargs in ((;), (; type=:accumulator, behavior_base=0.5, behavior_saturation=3.0), (; type=:attenuator, behavior_saturation=0.0))
        rule = BehaviorRule("b", mediator; kwargs...)
        bound = bindRule(rule, cellAccessor)
        #! binding and the reduction to a dead cell keep the endpoints
        for (r, b) in ((rule, bound), (deadCellRule(rule), deadCellRule(bound)))
            @test advanceBound(b, _CELL, 1.0, 0.1, 1.0) ≈ advanceRule(r, _CELL_VALUES, 1.0, 0.1; base=1.0)
            @test (@inferred advanceBound(b, _CELL, 1.0, 0.1, 1.0)) isa Float64
            @test advanceAllocations(b, _CELL, 1.0, 0.1, 1.0) == 0
        end
    end
end

@testset "bound rules — nested signals" begin
    inner = Mediator(; kind=:neutral, decreasing=Branch([Hill("pressure", 0.5, 2)], 0.0), increasing=Branch([Linear("damage", 0, 1)], 1.0), base_value=0.5)
    nested = Aggregator([Hill("oxygen", 5, 2), Aggregator([Heaviside("contacts", 1), ConstantSignal(0.5)]; kind=:mean), inner]; kind=:product)
    composed = Linear(Aggregator(["oxygen", "pressure"]; kind=:sum), 0, 20)
    rule = BehaviorRule("b", Mediator(; decreasing=Branch([composed], 0.0; kind=:max), increasing=Branch([nested, Aggregator()], 3.0; kind=:sum), base_value=1.0))
    checkBound(rule)
    #! a mediator used as an input needs its own base value
    orphan = BehaviorRule("b", Mediator(; increasing=Branch([Mediator(; increasing=Branch(["oxygen"], 1.0))], 1.0)))
    @test_throws ArgumentError bindRule(orphan, cellAccessor)
end

@testset "bound rules — many signals" begin
    #! long lists of mixed signals stay inferred and allocation-free, the median included
    signals = AbstractSignal[]
    for i in 1:40
        push!(signals, i % 4 == 0 ? Hill("oxygen", i, 2) : i % 4 == 1 ? Linear("pressure", 0, i; increasing=isodd(i ÷ 4)) :
                       i % 4 == 2 ? PartialHill(Reference("damage", 0.01i), 0.5, 1.5) : Heaviside("contacts", i % 7))
    end
    for kind in (:multivariate_hill, :sum, :mean, :median, :min, :geometric_mean)
        checkBound(BehaviorRule("b", Mediator(; decreasing=Branch(signals[1:17], 0.0; kind=kind), increasing=Branch(signals, 5.0; kind=kind), base_value=1.0)))
    end
end

@testset "median of a tuple" begin
    for xs in ((1.0,), (2.0, 1.0), (3.0, 1.0, 2.0), (1.0, 1.0, 1.0, 5.0), (4.0, 1.0, 3.0, 2.0), (0.5, 0.5, 2.0, 2.0, 7.0, -1.0), (1, 2.5, 3))
        @test aggregateResponse(Val(:median), xs) == median(collect(xs))
    end
    @test isnan(aggregateResponse(Val(:median), (1.0, NaN, 3.0)))
    xs = Tuple(rand(31))
    @test aggregateResponse(Val(:median), xs) == median(collect(xs))
end

@testset "bound rules — binding" begin
    rule = BehaviorRule("b", Mediator(; increasing=Branch(["oxygen", Hill("oxygen", 5, 2), "pressure"], 2.0)))
    #! the accessor is asked once per raw signal, and what it returns is not called
    asked = String[]
    bound = bindRule(rule, name -> (push!(asked, name); _ -> error("read while binding")))
    @test asked == ["oxygen", "oxygen", "pressure"]
    @test_throws ErrorException evaluateRule(bound, _CELL; base=1.0)
    @test_throws MissingSignalError bindRule(rule, name -> name == "oxygen" ? (cell -> cell.oxygen) : nothing)
    @test isnothing(bindRule(nothing, cellAccessor))
    #! binding again replaces the readers
    @test evaluateRule(bindRule(bound, cellAccessor), _CELL; base=1.0) ≈ evaluateRule(rule, _CELL_VALUES; base=1.0)
    @test isnothing(bindRule(nothing, cellAccessor; custom_aggregator=sum))
    #! any context: here a named tuple, and a dictionary
    @test evaluateRule(bindRule(rule, name -> (values -> values[name])), _CELL_VALUES; base=1.0) ≈ evaluateRule(rule, _CELL_VALUES; base=1.0)
end

@testset "bound rules — dead cells" begin
    rule = BehaviorRule("b", Mediator(; decreasing=Branch([Hill("pressure", 0.5, 2)], 0.0),
                                       increasing=Branch([Hill(RawSignal("oxygen", true), 5, 2), Hill("damage", 0.1, 2)], 3.0), base_value=1.0))
    bound = checkBound(deadCellRule(rule))
    @test rawSignalNames(bound) == ["oxygen"]
    #! a rule that is already bound keeps its readers
    @test evaluateRule(deadCellRule(bindRule(rule, cellAccessor)), _CELL) == evaluateRule(bound, _CELL)
    #! a constant that applies is all that is left, and reads nothing
    constant = BehaviorRule("b", Mediator(; increasing=Branch([Hill("damage", 0.1, 2), ConstantSignal(0.5, true)], 3.0; kind=:sum), base_value=1.0))
    @test isempty(rawSignalNames(checkBound(deadCellRule(constant))))
    silent = BehaviorRule("b", Mediator(; increasing=Branch([Hill("damage", 0.1, 2)], 3.0)))
    @test isnothing(bindRule(deadCellRule(silent), cellAccessor))
end

@testset "bound rules — custom formulas" begin
    rule = BehaviorRule("b", Mediator(; kind=:custom, decreasing=Branch([Linear("pressure", 0, 1)], 0.0; kind=:sum),
                                       increasing=Branch([Linear("oxygen", 0, 10), Linear("damage", 0, 1)], 4.0; kind=:custom), base_value=1.0))
    @test_throws UnsupportedRuleError bindRule(rule, cellAccessor)
    @test_throws UnsupportedRuleError evaluateRule(rule, _CELL_VALUES)
    @test_throws UnsupportedRuleError evaluateSignal(rule.mediator.increasing.aggregator, _CELL_VALUES)
    @test_throws ArgumentError Aggregator(:sum, ("oxygen",), sum)
    @test_throws ArgumentError Mediator(:neutral, Branch(), Branch(), 1.0, +)
    @test_throws UnsupportedRuleError bindRule(rule, cellAccessor; custom_aggregator=maximum)
    bound = bindRule(rule, cellAccessor; custom_aggregator=xs -> xs[1] * xs[2], custom_mediator=(D, U, b_min, b_base, b_max) -> b_base + U * b_max - D)
    @test evaluateBound(bound, _CELL, nothing) ≈ 1.0 + (0.75 * 0.2) * 4.0 - 0.4
    @test (@inferred evaluateBound(bound, _CELL, nothing)) isa Float64
    @test allocations(bound, _CELL, nothing) == 0
    #! the functions stay with the rule when it is bound again without them
    @test evaluateRule(bindRule(bound, cellAccessor), _CELL) == evaluateRule(bound, _CELL)
    #! and when it is reduced to the signals of a dead cell; a side with none left is 0, with no call to its function
    mixed = BehaviorRule("b", Mediator(; kind=:custom, decreasing=Branch([Linear("pressure", 0, 1)], 0.0; kind=:custom),
                                        increasing=Branch([Linear(RawSignal("oxygen", true), 0, 10), Linear("damage", 0, 1)], 4.0; kind=:custom), base_value=1.0))
    dead = deadCellRule(bindRule(mixed, cellAccessor; custom_aggregator=maximum, custom_mediator=(D, U, b_min, b_base, b_max) -> b_base + U * b_max - D))
    @test evaluateBound(dead, _CELL, nothing) ≈ 4.0
    @test (@inferred evaluateBound(dead, _CELL, nothing)) isa Float64
end

# At top level, as `evaluateBound` is, so that the measurement is of the calls alone.
function wrappedTotal(rules, cell, base)
    total = 0.0
    for rule in rules
        total += rule(cell, base)
    end
    return total
end
wrappedAllocations(rules, cell, base) = (wrappedTotal(rules, cell, base); @allocated wrappedTotal(rules, cell, base))

@testset "bound rules — one list of rules of different shapes" begin
    #! each shape is its own type, so a list of them is called through a wrapper with a fixed signature
    shapes = [BehaviorRule("a", Mediator(; increasing=Branch([PartialHill("oxygen", 5, 2)], 3.0))),
              BehaviorRule("b", Mediator(; decreasing=Branch([Linear("pressure", 0, 1; increasing=false), Heaviside("contacts", 2)], 0.0; kind=:mean))),
              BehaviorRule("c", Mediator(; kind=:neutral, increasing=Branch([Hill("damage", 0.1, 2), "ratio", RawSignal("dead", true)], 2.0; kind=:median)); type=:accumulator)]
    Wrapped = FunctionWrapper{Float64,Tuple{TestCell,Float64}}
    wrapped = Wrapped[Wrapped(let bound = bindRule(rule, cellAccessor); (cell, base) -> evaluateRule(bound, cell, base); end) for rule in shapes]
    @test wrappedTotal(wrapped, _CELL, 1.5) ≈ sum(evaluateRule(rule, _CELL_VALUES; base=1.5) for rule in shapes)
    @test wrappedAllocations(wrapped, _CELL, 1.5) == 0
end

@testset "bound rules — immutable and shared across threads" begin
    rule = BehaviorRule("b", Mediator(; decreasing=Branch([Hill("pressure", 0.5, 2)], 0.0), increasing=Branch([Linear("oxygen", 0, 10), Aggregator(["damage", "ratio"]; kind=:max)], 3.0), base_value=1.0))
    bound = bindRule(rule, cellAccessor)
    immutable(x) = !ismutabletype(typeof(x)) && all(immutable(getfield(x, i)) for i in 1:nfields(x) if !(getfield(x, i) isa Union{Function,Number,Nothing,String}))
    @test immutable(bound)
    cells = [TestCell(20rand(), rand(), rand(), rand(0:5), rand(Bool), rand(1:9) // 10) for _ in 1:2000]
    serial = [evaluateRule(bound, cell, 1.0) for cell in cells]
    threaded = similar(serial)
    Threads.@threads for i in eachindex(cells)
        threaded[i] = evaluateRule(bound, cells[i], 1.0)
    end
    @test threaded == serial
    #! any context: a named tuple, and a number
    @test evaluateRule(bindRule(rule, name -> (values -> getfield(values, Symbol(name)))), (oxygen=5.0, pressure=0.5, damage=0.2, ratio=0.1), 1.0) ≈
          evaluateRule(rule, Dict("oxygen" => 5.0, "pressure" => 0.5, "damage" => 0.2, "ratio" => 0.1))
    @test evaluateRule(bindRule(BehaviorRule("b", Mediator(; increasing=Branch(["x"], 4.0; kind=:sum), base_value=0.0)), name -> (x -> 2x)), 0.25, nothing) == 2.0
end
