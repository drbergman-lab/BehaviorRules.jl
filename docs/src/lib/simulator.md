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
dead = deadCellRule(live)   # `nothing` if none of its signals apply to dead cells

# for every live cell, at every step
evaluateRule(live, cell; base=base_value_of_the_behavior)
# for every dead cell, at every step
isnothing(dead) || evaluateRule(dead, cell; base=base_value_of_the_behavior)
```

Bind once per rule, before the simulation starts. Each distinct shape of
rule is compiled once, the first time it is evaluated. A rule without readers
is evaluated by the same code, with the raw signals looked up by name:
`evaluateRule(rule, Dict("oxygen" => 10.0); base)`.

## Custom aggregators and mediators

For a formula that is not among the [`aggregators`](@ref) or
[`mediators`](@ref), write `custom` as its name in the file,

```xml
<aggregator>custom</aggregator>
```

and pass the function when binding the rule:

```julia
bindRule(rule, accessor; custom_aggregator=xs -> sqrt(sum(abs2, xs)))
```

A custom aggregator is called with the tuple of its inputs, and a custom
mediator as `custom_mediator(D, U, b_min, b_base, b_max)`. Every `custom`
aggregator in the rule uses the one function, and so does every `custom`
mediator.

## API

```@autodocs
Modules = [BehaviorRules]
Pages = ["bind.jl"]
```
