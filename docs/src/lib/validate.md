```@meta
CollapsedDocStrings = true
```

# Checks

Checks on the names and parameters of a rule, for a program that reads rules
into its own types. Each returns a vector of [`ValidationIssue`](@ref), and
[`throwOnError`](@ref) turns errors into an `ArgumentError`.

```@autodocs
Modules = [BehaviorRules]
Pages = ["validate.jl"]
```
