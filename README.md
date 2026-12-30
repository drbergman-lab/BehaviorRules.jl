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
  `aggregateResponse`, `mediateResponse`, …).

```julia
using BehaviorRules

canonicalAggregator("Multivariate Hill")         # "multivariate_hill"
hillResponse(0.5, 0.5, 4)                        # 0.5
aggregateResponse("multivariate_hill", (1.0, 2.0))   # 0.75
mediateResponse("decreasing_dominant", 0.0, 0.75, 0.0, 1.0, 5.0)   # 4.0
throwOnError(validateHillParameters(0.5, -2; location="signal 'oxygen'"))   # ArgumentError
```

## Installation

BehaviorRules is registered in the
[BergmanLabRegistry](https://github.com/drbergman-lab/BergmanLabRegistry):

```julia
using Pkg
Pkg.Registry.add(RegistrySpec(url="https://github.com/drbergman-lab/BergmanLabRegistry"))
Pkg.add("BehaviorRules")
```
