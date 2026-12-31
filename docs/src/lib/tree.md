```@meta
CollapsedDocStrings = true
```

# Rules as a tree

The types that hold rules, and the evaluation of them. A program that reads
rules gets these from [`readRules`](@ref).

The direction of a signal, the kind of an aggregator or mediator, and the type
of a rule are type parameters, as is the type of every input, so each shape of
rule is its own concrete type: `Linear("oxygen", 0, 10; increasing=false)` is
a `Linear{:decreasing, RawSignal{Nothing}}`. The constructors take them as
ordinary arguments, and [`isIncreasing`](@ref), [`aggregatorType`](@ref),
[`mediatorType`](@ref), and [`ruleType`](@ref) read them back. To evaluate
rules for every agent of a simulation, see
[Evaluating rules in a simulator](simulator.md).

```@autodocs
Modules = [BehaviorRules]
Pages = ["signals.jl", "rules.jl", "tree_support.jl", "evaluate.jl", "dead_cells.jl"]
```
