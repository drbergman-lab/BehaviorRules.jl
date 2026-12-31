using BehaviorRules, Test

const _HTML_DIR = mktempdir()
const _FIXTURE = joinpath(@__DIR__, "assets", "extended_cell_rules.xml")

@testset "exportInteractiveHTML — produces a file" begin
    path = joinpath(_HTML_DIR, "explorer_out.html")
    exportInteractiveHTML(path, _FIXTURE)
    @test isfile(path)
    html = read(path, String)
    # Header / template substitutions
    @test occursin("Rule explorer", html)
    @test occursin("extended_cell_rules.xml", html)
    # CDN script
    @test occursin("cdn.plot.ly/plotly", html)
    # Each cell_type in the fixture should appear in the JSON dump
    for ct in ("increasing_partial_hill", "tent", "accumulator", "custom_mediator")
        @test occursin("\"cell_type\":\"$ct\"", html)
    end
    # Transformer + reference round-trip into JSON
    @test occursin("\"transformer\":\"partial_hill\"", html)
    @test occursin("\"reference\":{", html)
    # Custom mediator/aggregator survive into JSON
    @test occursin("\"name\":\"custom\"", html) ||
          occursin("\"aggregator\":\"custom\"", html)
    # No placeholders should remain unsubstituted
    @test !occursin("{{TITLE}}", html)
    @test !occursin("{{RULES_JSON}}", html)
end

@testset "exportInteractiveHTML — accepts a pre-parsed Vector{BehaviorRuleset}" begin
    rulesets = readRules(_FIXTURE)
    path = joinpath(_HTML_DIR, "explorer_out2.html")
    exportInteractiveHTML(path, rulesets; title="my explorer")
    @test isfile(path)
    html = read(path, String)
    @test occursin("my explorer", html)
end

@testset "exportInteractiveHTML — refuses to clobber without force" begin
    path = joinpath(_HTML_DIR, "explorer_out.html")
    @test isfile(path)
    @test_throws AssertionError exportInteractiveHTML(path, _FIXTURE)
    exportInteractiveHTML(path, _FIXTURE; force=true)
    @test isfile(path)
end

@testset "exportInteractiveHTML — bad path extension" begin
    @test_throws AssertionError exportInteractiveHTML(
        joinpath(_HTML_DIR, "bad.txt"), _FIXTURE)
end

@testset "exportInteractiveHTML — Save XML plumbing present" begin
    path = joinpath(_HTML_DIR, "explorer_save_test.html")
    exportInteractiveHTML(path, _FIXTURE; force=true)
    html = read(path, String)
    @test occursin("id=\"save-btn\"", html)
    @test occursin("rulesToXML", html)
    @test occursin("downloadXML", html)
end

@testset "exportInteractiveHTML — nested signals and names with special characters" begin
    nested = [Aggregator(["x"]; kind=:max), Mediator(; increasing=Branch(["x"], 1), base_value=0), ConstantSignal(1)]
    rules = Rules([BehaviorRuleset("a \"b\" \\c", [BehaviorRule("b", Mediator(; increasing=Branch(nested, 1)))])])
    html = read(exportInteractiveHTML(joinpath(_HTML_DIR, "nested.html"), rules), String)
    @test occursin("\"cell_type\":\"a \\\"b\\\" \\\\c\"", html)
    for kind in ("aggregator", "mediator", "constantsignal")
        @test occursin("\"composite\":\"$kind\"", html)
    end
end

@testset "exportInteractiveHTML — each transformer" begin
    signals = [PartialHill("x", 1, 2), Hill("x", 1, 2), Linear("x", 0, 1), Heaviside("x", 1), RawSignal("x")]
    rules = [BehaviorRuleset("c", [BehaviorRule("b", Mediator(; increasing=Branch(signals, 1)))])]
    html = read(exportInteractiveHTML(joinpath(_HTML_DIR, "transformers.html"), rules), String)
    for type in elementarySignalTypes()
        @test occursin("\"transformer\":\"$type\"", html)
    end
end

@testset "JSON text" begin
    json(x) = sprint(BehaviorRules._writeJSON, x)
    @test json(Any[nothing, true, 1, 0.5, Inf, :sum]) == "[null,true,1,0.5,null,\"sum\"]"
    @test json("\n\r\t\x01é") == "\"\\n\\r\\t\\u0001é\""
end
