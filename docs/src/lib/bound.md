```@meta
CollapsedDocStrings = true
```

# Evaluating rules in a simulator

A simulator evaluates each rule for every agent at every step, so the cost of
one evaluation matters. [`bindRule`](@ref) turns a rule into a
[`BoundRule`](@ref), in which everything that selects a formula is part of
the type: the direction of each signal, the kind of each aggregator and
mediator, the inputs of each aggregator, and the simulator's own function for
reading each raw signal. Julia compiles one method for the whole rule, so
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

Bind once per rule and cell type, before the simulation starts: binding
itself is not fast, and each distinct shape of rule is compiled once, the
first time it is evaluated. The values agree with
`evaluateRule(rule, values; base)` on the unbound rule, which stays the
reference.

```@autodocs
Modules = [BehaviorRules]
Pages = ["bound.jl"]
```
