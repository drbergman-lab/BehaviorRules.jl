using BehaviorRules, Test
import CSV

function _withCSV(f, text)
    mktempdir() do dir
        path = joinpath(dir, "rules.csv")
        write(path, text)
        f(path)
    end
end
_readCSV(text) = _withCSV(readRules, text)
_rows(path) = filter(line -> !isempty(line) && !startswith(line, "//"), strip.(readlines(path)))
_exported(rules) = mktempdir() do dir
    _rows(writeRules(joinpath(dir, "rules.csv"), rules))
end
_increasing(inputs, max_response=1.0) = Rules([BehaviorRuleset("c", [BehaviorRule("b", Mediator(; increasing=Branch(inputs, max_response)))])])

@testset "each form of row" begin
    for (row, signal) in (
            "c,x,increases,b,1.0,0.5,4.0,0"                             => PartialHill("x", 0.5, 4),
            "c,x (from 0.25),increases,b,1.0,0.5,4.0,0"                 => PartialHill(Reference("x", 0.25), 0.5, 4),
            "c,(decreasing) x (from 5.0),increases,b,1.0,0.5,4.0,0"     => PartialHill(Reference("x", 5; increasing=false), 0.5, 4),
            "c,x (from 15.0),increases (hill),b,1.0,20.0,4.0,1"         => Hill(Reference(RawSignal("x", true), 15), 20, 4),
            "c,x,increases (linear),b,1.0,0.5,1.2,0"                    => Linear("x", 0.5, 1.2),
            "c,(decreasing) x,increases (linear),b,1.0,0.5,1.2,1"       => Linear(RawSignal("x", true), 0.5, 1.2; increasing=false),
            "c,(decreasing) custom:x,increases (heaviside),b,1.0,0.5,,0" => Heaviside("custom:x", 0.5; increasing=false),
            "c,x,increases (identity),b,1.0,,,1"                        => RawSignal("x", true),
            "c,(decreasing) x (from 2.0),increases (identity),b,1.0,,,0" => Reference("x", 2; increasing=false))
        rules = _increasing([signal])
        @test _readCSV(row) == rules
        @test _exported(rules) == [row]
    end
    @test _readCSV("c,x,increases (Step),b,1,1,,0") == _increasing([Heaviside("x", 1)])
end

@testset "rows make rules" begin
    rules = _readCSV("""
    // a comment

    a,pressure,decreases,cycle entry,0.0,0.5,4.0,0
    b,oxygen,increases,migration speed,2.0,5,1,False
    a,oxygen,increases,cycle entry,3.0,10,2,true
    a,(decreasing) oxygen (from 5.0),increases,cycle entry,3.0,1e-1,4.0,1
    a,oxygen,increases (hill),apoptosis,1.0,30,10,0
    """)
    cycle = BehaviorRule("cycle entry", Mediator(; decreasing=Branch([PartialHill("pressure", 0.5, 4)], 0),
        increasing=Branch([PartialHill(RawSignal("oxygen", true), 10, 2),
                           PartialHill(Reference(RawSignal("oxygen", true), 5; increasing=false), 0.1, 4)], 3)))
    @test rules == Rules([
        BehaviorRuleset("a", [cycle, BehaviorRule("apoptosis", Mediator(; increasing=Branch([Hill("oxygen", 30, 10)], 1)))]),
        BehaviorRuleset("b", [BehaviorRule("migration speed", Mediator(; increasing=Branch([PartialHill("oxygen", 5, 1)], 2)))])])
    mktempdir() do dir
        @test readRules(writeRules(joinpath(dir, "rules.csv"), rules)) == rules
    end
    @test _readCSV("") == Rules()
    @test _readCSV("//\n") == Rules()
end

@testset "rows that are not rules" begin
    @test_throws AssertionError _readCSV("c,x,increases,b,1.0,0.5,4.0,0\nc,y,increases,b,2.0,0.5,4.0,0\n")
    @test_throws AssertionError _readCSV("c,x,raises,b,1.0,0.5,4.0,0\n")
    @test_throws AssertionError _readCSV("c,x,increases (heaviside),b,1.0,0.5,4.0,0\n")
    @test_throws AssertionError _readCSV("c,x (from 1.0),increases (linear),b,1.0,0.5,4.0,0\n")
    @test_throws ArgumentError readRules("no_such_file.csv")
    @test_throws ArgumentError _readCSV("c,x,increases (sigmoid),b,1.0,0.5,4.0,0\n")
    @test_throws ArgumentError _readCSV("c,(up) x,increases (linear),b,1.0,0.5,4.0,0\n")
    @test_throws ArgumentError _readCSV("c,x,increases,b,1.0,0.0,4.0,0\n")
    @test_throws ArgumentError _readCSV("c,x,increases,b,1.0,0.5,-4.0,0\n")
    @test_throws ArgumentError _readCSV("c,x,increases,b,1.0,0.5,4.0,0\nc,y,decreases,b,2.0,0.5,4.0,0\n")
end

@testset "an error about a value shows its rows" begin
    message(rows...) = try
        _readCSV(join(rows, "\n"))
        ""
    catch err
        err isa ArgumentError ? err.msg : rethrow()
    end
    good = "c,y,increases,b,1.0,0.5,4.0,0"
    for bad in ("c,x,increases,b,1.0,0.0,4.0,1", "c,x,increases,b,1.0,-0.5,4.0,1", "c,x,increases,b,1.0,0.5,0.0,1",
                "c,x,increases (sigmoid),b,1.0,0.5,,0")
        @test occursin(bad, message(good, bad))
        @test !occursin(good, message(good, bad))
    end
    for (signal, parts) in ("grad(oxygen)" => ["Unrecognized signal 'grad(oxygen)'", "PhysiCell allows", "'oxygen gradient'"],
                            "(decreasing) grad(oxygen) (from 5.0)" => ["Unrecognized signal 'grad(oxygen)'", "'oxygen gradient'"],
                            "oxygen (low)" => ["Unrecognized signal 'oxygen (low)'", "'(from <value>)'"],
                            "oxygen (above 5.0)" => ["Unrecognized signal 'oxygen (above 5.0)'"],
                            "oxygen)" => ["Unrecognized signal 'oxygen)'"],
                            "oxygen (from low)" => ["Could not read 'low' as a number"])
        bad = "c,$signal,increases,b,1.0,0.5,4.0,0"
        text = message(good, bad)
        @test all(occursin(text), [parts; bad])
        @test !occursin(good, text)
    end
    #! two sides that disagree show every row of the behavior and no other
    decreasing = "c,x,decreases (linear),b,2.0,0.5,1.5,0"
    text = message(good, decreasing, "c,z,increases,other,1.0,0.5,4.0,0", "d,z,increases,b,1.0,0.5,4.0,0")
    @test endswith(text, "in the CSV:\n\t$good\n\t$decreasing")
end

@testset "a header row" begin
    message(text) = try
        _readCSV(text)
        ""
    catch err
        err isa ArgumentError ? err.msg : rethrow()
    end
    good = "default,pressure,decreases,cycle entry,0.0,0.5,4,0"
    for header in ("cell_type,signal,response,behavior,saturation_value,half_max,hill_power,applies_to_dead",
                   "cell_type,signal,response,behavior,max_response,p₁,p₂,applies_to_dead",
                   "Cell Type,Signal,Direction,Behavior,Max Response,Half Max,Hill Power,Applies To Dead",
                   "cell_type,(s₁) signal (s₂),response (s₃),behavior,max_response,p₁,p₂,applies_to_dead")
        for text in (header, "$header\n$good\n", "// a comment\n\n$header\n$good\n", "$good\n$header\n")
            msg = message(text)
            @test all(occursin(msg), ["looks like a header row", "Delete the row", "'//'"])
            @test endswith(msg, "\n\t$header")
            @test !occursin("missing a column", msg)
        end
        @test _readCSV("// $header\n$good\n") == _readCSV(good)
    end
    @test occursin("looks like a header row", message("cell_type,signal,response,behavior\n$good\n"))
    #! a cell type and a signal can have the names of their columns
    @test _readCSV("cell_type,signal,increases,b,1.0,0.5,4.0,0\n") ==
          Rules([BehaviorRuleset("cell_type", [BehaviorRule("b", Mediator(; increasing=Branch([PartialHill("signal", 0.5, 4)], 1)))])])
end

@testset "a row that is missing a column" begin
    for row in ("c,x,increases,b,0,0.5,4", "default,pressure,decreases,cycle entry,0.0,0.5", ",x,increases,b,0,0.5,4")
        @test_throws ArgumentError _readCSV("$row\n")
        @test_throws "is missing applies_to_dead. The row is likely missing a column:\n\t" _readCSV("$row\n")
    end
end

@testset "without the CSV package" begin
    script = """
    using BehaviorRules
    needsCSV(f) = try f() catch err; err isa ArgumentError && occursin("using CSV", err.msg) end
    path = ARGS[1]
    print(needsCSV(() -> readRules(path)), needsCSV(() -> writeRules(path, Rules(); force=true)))"""
    _withCSV("") do path
        @test read(`$(Base.julia_cmd()) --project=$(Base.active_project()) -e $script $path`, String) == "truetrue"
    end
end

@testset "writing" begin
    mktempdir() do dir
        path = joinpath(dir, "rules.csv")
        rules = _increasing(["x"])
        @test writeRules(path, rules) == path
        @test_throws ArgumentError writeRules(path, rules)
        writeRules(path, Rules(); force=true)
        @test isempty(_rows(path))
        #! the extension of the file says which format it is in
        capitals, xml = joinpath(dir, "CAPITALS.CSV"), joinpath(dir, "rules.xml")
        @test _rows(writeRules(capitals, rules)) == ["c,x,increases (identity),b,1.0,,,0"]
        @test startswith(read(writeRules(xml, rules), String), "<?xml")
        @test readRules(capitals) == readRules(xml) == rules
    end
end

@testset "what a row cannot say is a comment" begin
    #! a nested mediator is written as rows, wherever it is among its siblings
    elementary = PartialHill("pressure", 0.5, 4)
    nested = Mediator(; decreasing=Branch([Hill("oxygen", 2, 20)]), increasing=Branch([Heaviside("glucose", 10)]), base_value=0.0)
    rows = _exported(_increasing([elementary, nested]))
    @test "c,pressure,increases,b,1.0,0.5,4.0,0" in rows
    @test length(rows) == 3
    @test sort(_exported(_increasing([nested, elementary]))) == sort(rows)
    @test _exported(_increasing([Aggregator([elementary, "x"]; kind=:max)])) ==
          ["c,pressure,increases,b,1.0,0.5,4.0,0", "c,x,increases (identity),b,1.0,,,0"]

    rate = Rules([BehaviorRuleset("c", [BehaviorRule("b", Mediator(; kind=:neutral, increasing=Branch(["x"], 1; kind=:sum), base_value=0.5); type=:accumulator, behavior_saturation=2)])])
    mktempdir() do dir
        text = read(writeRules(joinpath(dir, "rules.csv"), rate), String)
        @test occursin("accumulator with base value 0.5 using a neutral mediator", text)
        @test occursin("increasing to 1.0 using a sum aggregator", text)
    end

    #! a row cannot leave its max response to the simulator: not written, and no file is left
    mktempdir() do dir
        path = joinpath(dir, "rules.csv")
        @test_throws "has no max response" writeRules(path, _increasing([elementary], nothing))
        @test !isfile(path)
    end
    #! nor read
    @test_throws "has no max_response" _readCSV("c,pressure,increases,b,,0.5,4.0,0\n")
end

@testset "a signal with no row" begin
    mktempdir() do dir
        path = joinpath(dir, "rules.csv")
        err = try
            writeRules(path, _increasing([Hill(Linear("pressure", 0, 1), 0.5, 2)]))
        catch e
            e
        end
        @test err == UnsupportedSignalTypeError("c", "b", "pressure", "hill")
        @test occursin("cannot be written as a CSV row", sprint(showerror, err))
        @test !isfile(path)
        @test_throws UnsupportedSignalTypeError writeRules(path, _increasing([ConstantSignal(1)]))
    end
end
