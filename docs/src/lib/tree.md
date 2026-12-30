```@meta
CollapsedDocStrings = true
```

# Rules as a tree

The types that hold rules, and the reference evaluation of them. A program
that reads rules gets these from [`readRules`](@ref). To evaluate them for
every agent of a simulation, see
[Evaluating rules in a simulator](bound.md).

```@autodocs
Modules = [BehaviorRules]
Pages = ["tree.jl", "evaluate.jl", "dead_cells.jl"]
```
