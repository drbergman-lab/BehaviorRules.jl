```@meta
CollapsedDocStrings = true
```

# Evaluating rules in a simulator

A simulator evaluates each rule for every agent at every step, so the cost of
one evaluation matters. Everything that selects a formula is already part of
the type of a rule as read: the direction of each signal, the kind of each
aggregator and mediator, and the inputs of each aggregator. The one thing a
file cannot say is how the simulator reads a raw signal. [`bindRule`](@ref)
returns the same rule with the simulator's own reader in each
[`RawSignal`](@ref). Julia then compiles one method for the whole rule, so
evaluating it makes no decisions at run time about which formula to use and
allocates nothing.

```julia
rules = readRules("cell_rules.xml")
readers = Dict("oxygen" => (cell -> cell.oxygen), "pressure" => (cell -> cell.pressure))

rule = rules[1].rules[1]
live = bindRule(rule, name -> get(readers, name, nothing))
# optional: a separate rule for dead cells, or `nothing` if no signal applies to them
dead = bindRule(deadCellRule(rule, rules.dead_cells), name -> get(readers, name, nothing))

# for every cell, at every step
evaluateRule(live, cell; base=base_value_of_the_behavior)
```

Bind once per rule, before the simulation starts. Each distinct shape of
rule is compiled once, the first time it is evaluated. A rule without readers
is evaluated by the same code, with the raw signals looked up by name:
`evaluateRule(rule, Dict("oxygen" => 10.0); base)`.

```@autodocs
Modules = [BehaviorRules]
Pages = ["bind.jl"]
```
