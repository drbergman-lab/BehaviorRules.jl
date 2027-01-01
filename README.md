# BehaviorRules

[![Stable](https://img.shields.io/badge/docs-stable-blue.svg)](https://drbergman-lab.github.io/BehaviorRules.jl/stable/)
[![Dev](https://img.shields.io/badge/docs-dev-blue.svg)](https://drbergman-lab.github.io/BehaviorRules.jl/dev/)
[![Build Status](https://github.com/drbergman-lab/BehaviorRules.jl/actions/workflows/CI.yml/badge.svg?branch=main)](https://github.com/drbergman-lab/BehaviorRules.jl/actions/workflows/CI.yml?query=branch%3Amain)
[![Coverage](https://codecov.io/gh/drbergman-lab/BehaviorRules.jl/branch/main/graph/badge.svg)](https://codecov.io/gh/drbergman-lab/BehaviorRules.jl)

The specification of signal → behavior rules for agent-based models: how the
signals an agent senses change its behaviors.

It is for programs that read, check, or evaluate such rules, and gives them
one definition of:

- the accepted names of signal types, aggregators, mediators, and behavior
  types (`canonicalSignalType`, `canonicalAggregator`, …);
- the checks on rule parameters (`validateHillParameters`,
  `validateResponseLimits`, …), which return `ValidationIssue`s;
- the response formulas (`hillResponse`, `linearResponse`,
  `aggregateResponse`, `mediateResponse`, …);
- rules as a tree of types (`Hill`, `Aggregator`, `Mediator`,
  `BehaviorRule`, …), with the direction of each signal and the kind of each
  aggregator and mediator as type parameters, so that evaluating a rule
  (`evaluateRule`) chooses its formulas at compile time and allocates nothing;
- the next value of a behavior over a time step (`advanceRule`), whether its
  rule sets the behavior or moves it at a rate;
- a simulator's own readers for the raw signals of a rule (`bindRule`);
- the XML file format for rules (`readRules`, `writeRules`,
  `validateRulesFile`), and a CSV format with one row per signal, which
  `readRules` and `writeRules` also use when the CSV package is loaded;
- a printed summary of rules (`summarizeRules`), and a readable display of a rule,
  a ruleset, or all the rules of a file;
- plots of a rule: an interactive HTML page (`exportInteractiveHTML`) and a
  recipe for Plots.jl.

```julia
using BehaviorRules

canonicalAggregator("Multivariate Hill")         # "multivariate_hill"
hillResponse(0.5, 0.5, 4)                        # 0.5
aggregateResponse("multivariate_hill", (1.0, 2.0))   # 0.75
mediateResponse("decreasing_dominant", 0.0, 0.75, 0.0, 1.0, 5.0)   # 4.0
throwOnError(validateHillParameters(0.5, -2; location="signal 'oxygen'"))   # ArgumentError

rule = BehaviorRule("cycle entry", Mediator(; increasing=Branch([PartialHill("oxygen", 10, 2)], 3.0)))
evaluateRule(rule, Dict("oxygen" => 10.0); base=1.0)   # 2.0
writeRules("rules.xml", Rules([BehaviorRuleset("tumor", [rule])]))
readRules("rules.xml")
```

## Installation

BehaviorRules is registered in the
[BergmanLabRegistry](https://github.com/drbergman-lab/BergmanLabRegistry):

```julia
using Pkg
Pkg.Registry.add(RegistrySpec(url="https://github.com/drbergman-lab/BergmanLabRegistry"))
Pkg.add("BehaviorRules")
```
