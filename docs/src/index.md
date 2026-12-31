```@meta
CurrentModule = BehaviorRules
```

# BehaviorRules

[BehaviorRules](https://github.com/drbergman-lab/BehaviorRules.jl) is the
specification of signal → behavior rules for agent-based models. A rule says
how the signals an agent senses change one of its behaviors: each signal is
transformed into a response, the responses that increase the behavior and
those that decrease it are each combined by an aggregator, and a mediator
turns the two results into the behavior's value or rate of change.

The package is for programs that read, check, or evaluate such rules. Its
first three parts are functions of plain strings and numbers:

- [Names](lib/names.md): the accepted signal types, aggregators, mediators,
  behavior types, and directions, with their canonical spellings.
- [Checks](lib/validate.md): whether the parameters of a rule are valid,
  reported as [`ValidationIssue`](@ref)s.
- [Response formulas](lib/formulas.md): the transformers, aggregators, and
  mediators, with defined results at the edges of their domains.

The others hold whole rules:

- [Rules as a tree](lib/tree.md): types for signals, rules, and rulesets, and
  the evaluation of them.
- [Evaluating rules in a simulator](lib/simulator.md): giving a rule the
  simulator's readers, so that it is evaluated for every agent at every step
  with no dispatch at run time and no allocation.
- [Files and profiles](lib/files.md): reading and writing rules as XML or CSV,
  and checking them against the part of the standard that one program accepts.
- [Exploring rules](lib/explore.md): a printed summary of rules, a rule's value at chosen signal values, an
  interactive page of the rules in a file, and plots with Plots.jl.

[The rules](@ref) describes the parts of a rule and their formulas,
[The file format](@ref) describes the XML, and [The CSV format](@ref) the CSV.

```julia
using BehaviorRules

rules = readRules("rules.xml")
rule = rules.rulesets[1].rules[1]
evaluateRule(rule, Dict("oxygen" => 20.0, "pressure" => 0.1); base=0.001)
```

## Installation

BehaviorRules is registered in the
[BergmanLabRegistry](https://github.com/drbergman-lab/BergmanLabRegistry):

```julia
using Pkg
Pkg.Registry.add(RegistrySpec(url="https://github.com/drbergman-lab/BergmanLabRegistry"))
Pkg.add("BehaviorRules")
```

```@index
```

```@docs
BehaviorRules
```
