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

The package is for programs that read, check, or evaluate such rules. It has
three parts, all functions of plain strings and numbers:

- [Names](lib/names.md): the accepted signal types, aggregators, mediators,
  behavior types, and directions, with their canonical spellings.
- [Checks](lib/validate.md): whether the parameters of a rule are valid,
  reported as [`ValidationIssue`](@ref)s.
- [Response formulas](lib/formulas.md): the transformers, aggregators, and
  mediators, with defined results at the edges of their domains.

[The rules](@ref) describes the parts of a rule and their formulas.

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
