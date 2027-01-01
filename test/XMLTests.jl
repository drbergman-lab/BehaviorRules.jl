using BehaviorRules, Test

const _SCHEMA = joinpath(@__DIR__, "..", "schemas", "behavior_rules-1.0.xsd")

_rulesXML(body; attributes="") = """<behavior_rulesets$attributes><behavior_ruleset name="c">$body</behavior_ruleset></behavior_rulesets>"""
_behaviorXML(body) = _rulesXML("""<behavior name="b">$body</behavior>""")
_signalXML(signal) = _behaviorXML("""<base_value>1</base_value><increasing_signals><max_response>2</max_response>$signal</increasing_signals>""")

function _withFile(f, text)
    mktempdir() do dir
        path = joinpath(dir, "rules.xml")
        write(path, text)
        f(path)
    end
end
_read(text; kwargs...) = _withFile(path -> readRules(path; kwargs...), text)
_report(text; kwargs...) = _withFile(path -> validateRulesFile(path; kwargs...), text)
_signal(text) = only(only(only(_read(_signalXML(text)).rulesets).rules).mediator.increasing.aggregator.inputs)

@testset "write then read" begin
    rule = BehaviorRule("cycle entry", Mediator(; kind="increasing dominant",
        decreasing=Branch([PartialHill("pressure", 0.5, 2), Linear(Aggregator(["a", ConstantSignal(2)]; kind=:sum), 0, 4; increasing=false)], 0.0),
        increasing=Branch([Hill(Reference("oxygen", 0.1), 0.3, 2), Heaviside("time", 3), Heaviside("time", 5; increasing=false),
                           Reference("x", 2.0; increasing=false), RawSignal("debris", true), ConstantSignal(0.25, true), PartialHill(Reference(Heaviside("z", 1e-5), 0.5; increasing=false), 0.25, 3),
                           Mediator(; base_value=0.5, increasing=Branch(["y"], 1.0)), Mediator(; base_value=0.5, decreasing=Branch(["y"], 0.1))], 3.0; kind=:mean),
        base_value=1.0))
    rate = BehaviorRule("speed", Mediator(; base_value=-0.1, increasing=Branch([Hill("oxygen", 1, 1)], 0.2)); type=:accumulator, behavior_base=0, behavior_saturation=5)
    rules = Rules([BehaviorRuleset("tumor", [rule, rate]), BehaviorRuleset("stroma", [BehaviorRule("b", Mediator(; increasing=Branch(["x"])))]),
                   BehaviorRuleset("none", BehaviorRule[])])
    mktempdir() do dir
        path = joinpath(dir, "rules.xml")
        @test writeRules(path, rules) == path
        @test readRules(path) == rules
        @test isempty(validateRulesFile(path))
        text = read(path, String)
        @test occursin("""<behavior_rulesets version="1.0">""", text)
        #! the half-max of a signal with a reference is written as a value of the signal
        @test occursin("<half_max>0.3</half_max>", text)
        @test occursin("""<signal name="time" type="heaviside" id="2">""", text)
        @test occursin("""<signal type="mediator" id="1">""", text)
        @test !occursin("""name="oxygen" type="hill" id""", text)
        @test_throws ArgumentError writeRules(path, Rules())
        writeRules(path, Rules(); force=true)
        @test readRules(path) == Rules()
        xmllint = Sys.which("xmllint")
        if !isnothing(xmllint)
            writeRules(path, rules; force=true)
            @test success(pipeline(`$xmllint --noout --schema $_SCHEMA $path`; stdout=devnull, stderr=devnull))
        end
    end
end

@testset "grad(x) is not a signal name" begin
    hill(name) = """<signal name="$name"><half_max>2</half_max><hill_power>3</hill_power></signal>"""
    nested = """<signal type="aggregator">$(hill("grad(growth factor)"))</signal>"""
    for (signal, substrate) in (hill("grad(oxygen)") => "oxygen", """<signal name="grad(glucose)" type="identity"/>""" => "glucose", nested => "growth factor")
        expected = ["behavior 'b' of cell type 'c'", "Unrecognized signal 'grad($substrate)'", "PhysiCell allows", "'$substrate gradient'"]
        @test_throws expected _read(_signalXML(signal))
        issue = only(_report(_signalXML(signal)).issues)
        @test issue.severity == :error && occursin("grad($substrate)", issue.message)
    end
    @test_throws "Write 'oxygen gradient'" RawSignal("grad(oxygen)")
    #! only that pattern is rejected
    for name in ("oxygen gradient", "gradient of oxygen", "grad oxygen", "gradual(x) change")
        @test _signal("""<signal name="$name" type="identity"/>""") == RawSignal(name)
    end
end

@testset "defaults and spellings when reading" begin
    rule = only(only(_read(_behaviorXML("""<increasing_signals><signal name="x"><half_max>2</half_max><hill_power>3</hill_power></signal></increasing_signals>""")).rulesets).rules)
    @test rule == BehaviorRule("b", Mediator(; increasing=Branch([PartialHill("x", 2, 3)])))

    @test _signal("""<signal name="x" type="Step"><threshold>1</threshold><type>Decreasing</type><applies_to_dead>true</applies_to_dead></signal>""") ==
          Heaviside(RawSignal("x", true), 1; increasing=false)
    @test _signal("""<signal name="x" type="identity"/>""") == RawSignal("x", false)
    @test _signal("""<signal type="constant"><value>2.5</value></signal>""") == ConstantSignal(2.5, false)
    @test _signal("""<signal type="constant"><value>2.5</value><applies_to_dead>1</applies_to_dead></signal>""") == ConstantSignal(2.5, true)
    @test _signal("""<signal type="identity"><signal name="x" type="linear"><signal_min>0</signal_min><signal_max>1</signal_max></signal></signal>""") == Linear("x", 0, 1)
    #! the half-max is the number in the file, with or without a reference
    referenced = _signal("""<signal name="x" type="hill"><half_max>0.3</half_max><hill_power>2</hill_power><reference><value>0.1</value></reference></signal>""")
    @test referenced == Hill(Reference("x", 0.1), 0.3, 2)
    @test referenced.half_max === 0.3
    @test evaluateSignal(referenced, Dict("x" => 0.3)) == 0.5
    below = _signal("""<signal name="x" type="partial_hill"><half_max>1</half_max><hill_power>1</hill_power><reference><type>decreasing</type><value>3</value></reference></signal>""")
    @test below == PartialHill(Reference("x", 3; increasing=false), 1, 1)
end

@testset "findings when reading" begin
    kinds(report) = [(i.severity, i.kind) for i in report.issues]
    hill(extra) = _signalXML("""<signal name="x" type="hill"><half_max>1</half_max><hill_power>2</hill_power>$extra</signal>""")

    #! an unrecognized element is skipped with a warning, or is an error on request
    @test kinds(_report(hill("<bogus/>"))) == [(:warning, :unrecognized)]
    @test kinds(_report(hill("<bogus/>"); unrecognized=:error)) == [(:error, :unrecognized)]
    @test (@test_logs (:warn, r"unrecognized element <bogus>") _read(hill("<bogus/>"))) == _read(hill(""))
    @test_throws ArgumentError _read(hill("<bogus/>"); unrecognized=:error)
    @test kinds(_report(_rulesXML("<bogus/>"))) == [(:warning, :unrecognized)]
    @test kinds(_report("<behavior_rulesets><bogus/></behavior_rulesets>")) == [(:warning, :unrecognized)]
    @test kinds(_report(hill("<reference><value>0</value><bogus/></reference>"))) == [(:warning, :unrecognized)]
    @test kinds(_report(hill("<type>increasing</type>"))) == [(:warning, :no_effect)]

    #! so is a behavior with no signals
    empty = _behaviorXML("<base_value>2</base_value>")
    @test kinds(_report(empty)) == [(:warning, :no_signals)]
    @test kinds(_report(empty; no_signals=:error)) == [(:error, :no_signals)]
    @test only(only((@test_logs (:warn, r"no signals") _read(empty)).rulesets).rules).mediator.base_value == 2.0
    @test_throws ArgumentError _read(empty; no_signals=:error)
    @test_throws ArgumentError _read(empty; no_signals=:fatal)

    #! an aggregator with no signals is left out, with whatever only transforms one
    hollow = _signalXML("""<signal type="aggregator"/><signal type="linear"><signal_min>0</signal_min><signal_max>1</signal_max><signal type="aggregator"/></signal><signal name="x" type="identity"/>""")
    @test kinds(_report(hollow)) == [(:warning, :no_signals), (:warning, :no_signals)]
    @test kinds(_report(hollow; no_signals=:error)) == [(:error, :no_signals), (:error, :no_signals)]
    @test (@test_logs (:warn, r"left out") (:warn, r"left out") _read(hollow)) == _read(_signalXML("""<signal name="x" type="identity"/>"""))

    #! a bad rule is reported and the others are still read
    two = _rulesXML("""<behavior name="bad"><increasing_signals><signal name="x" type="hill"><hill_power>2</hill_power></signal></increasing_signals></behavior>
                       <behavior name="good"><increasing_signals><signal name="x" type="identity"/></increasing_signals></behavior>""")
    report = _report(two)
    @test kinds(report) == [(:error, :missing)]
    @test !isvalid(report) && !isempty(report)
    @test occursin("behavior 'bad' of cell type 'c'", only(report.issues).where)
    @test occursin("1 error(s), 0 warning(s)", sprint(show, report))
    @test occursin("no issues found", sprint(show, _report(hill(""))))
    @test_throws "missing required <half_max>" _read(two)

    for bad in ("""<signal name="x" type="sigmoid"/>""",
                """<signal type="hill"><half_max>1</half_max><hill_power>2</hill_power></signal>""",
                """<signal name="x" type="linear"><signal_min>0</signal_min><signal_max>1</signal_max><signal name="y" type="identity"/></signal>""",
                """<signal name="x" type="linear"><signal_min>1</signal_min><signal_max>0</signal_max></signal>""",
                """<signal name="x" type="linear"><signal_min>one</signal_min><signal_max>2</signal_max></signal>""",
                """<signal name="x" type="heaviside"><threshold>1</threshold><type>sideways</type></signal>""",
                """<signal name="x" type="heaviside"><threshold>1</threshold><applies_to_dead>maybe</applies_to_dead></signal>""",
                """<signal type="constant"><value>1</value><applies_to_dead>maybe</applies_to_dead></signal>""",
                """<signal name="x" type="hill"><half_max>1</half_max><hill_power>2</hill_power><reference><value>3</value></reference></signal>""",
                """<signal type="aggregator"><aggregator>bogus</aggregator></signal>""",
                """<signal type="mediator"><mediator>bogus</mediator></signal>""")
        @test kinds(_report(_signalXML(bad))) == [(:error, :invalid)]
    end
    @test kinds(_report(_behaviorXML("""<type>bogus</type><increasing_signals><signal name="x" type="identity"/></increasing_signals>"""))) == [(:error, :invalid)]
    @test kinds(_report(_behaviorXML("<base_value>3</base_value><increasing_signals><max_response>2</max_response></increasing_signals>"))) == [(:error, :invalid)]
    @test kinds(_report(_signalXML("""<signal type="aggregator"><max_response>1</max_response><signal name="x" type="identity"/></signal>"""))) == [(:warning, :no_effect)]
    @test kinds(_report(_signalXML("""<signal type="linear"><signal_min>0</signal_min><signal_max>1</signal_max><applies_to_dead>1</applies_to_dead><signal name="x" type="identity"/></signal>"""))) == [(:warning, :no_effect)]

    #! findings about the file itself
    @test kinds(_report("<rules/>")) == [(:error, :invalid)]
    @test kinds(_report("<behavior_rulesets><behavior_ruleset/></behavior_rulesets>")) == [(:error, :missing)]
    @test kinds(_report(_rulesXML("<behavior/>"))) == [(:error, :missing)]
    @test kinds(_report(_rulesXML(""; attributes=""" bogus="1" """))) == [(:warning, :unrecognized)]
    @test kinds(_report(_rulesXML(""; attributes=""" bogus="1" """); unrecognized=:error)) == [(:error, :unrecognized)]
    @test isempty(_report(_rulesXML(""; attributes=""" version="1.0" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:noNamespaceSchemaLocation="behavior_rules-1.0.xsd" """)))
    @test kinds(_report(_rulesXML(""; attributes=""" version="2.0" """))) == [(:error, :invalid)]
    @test kinds(_report(_rulesXML(""; attributes=""" version="one" """))) == [(:error, :invalid)]
    @test kinds(_report(_rulesXML(""; attributes=""" version="1.3" """))) == [(:warning, :invalid)]
    @test kinds(_report("<behavior_rulesets>")) == [(:error, :invalid)]
    @test kinds(validateRulesFile(joinpath(tempdir(), "no such rules file.xml"))) == [(:error, :invalid)]
    @test_throws ArgumentError readRules(joinpath(tempdir(), "no such rules file.xml"))

    #! the profile is checked on what could be read
    constant = _signalXML("""<signal type="constant"><value>1</value></signal>""")
    @test isempty(_report(constant))
    @test kinds(_report(constant; profile=RuleProfile(; name="no constants", signal_types=collect(elementarySignalTypes())))) == [(:error, :unsupported)]
end
