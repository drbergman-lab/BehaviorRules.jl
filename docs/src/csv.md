# The CSV format

Rules can also be stored as a CSV file with one row per signal. The file has no
header row, and lines that start with `//` are comments. Reading a file with a
header row is an error: delete the row, or start it with `//`.

```
// cell_type,signal,response,behavior,max_response,p₁,p₂,applies_to_dead
tumor,pressure,decreases,cycle entry,0.0,0.5,4.0,0
tumor,(decreasing) oxygen (from 5.0),increases,cycle entry,0.003,0.5,4.0,0
tumor,oxygen,increases (linear),migration speed,1.0,5.0,38.0,0
```

| Column | Meaning |
|--------|---------|
| `cell_type` | the cell type of the rule |
| `signal` | the name of the raw signal, with an optional direction before it and reference after it |
| `response` | `increases` or `decreases`: the side of the rule the signal is on, with an optional signal type after it |
| `behavior` | the behavior of the rule |
| `max_response` | the max response of that side of the rule; it cannot be left empty |
| `p₁`, `p₂` | the parameters of the signal type |
| `applies_to_dead` | whether the signal applies to dead cells: `0`, `1`, `true`, or `false` |

The rows with the same cell type and behavior make one rule, and those on the
same side of it must give the same `max_response`. The rule is a setter with
the `decreasing_dominant` mediator and `multivariate_hill` aggregators, and its
base value is the behavior's value for the cell type.

## Signal types

The signal type goes in parentheses after the response, as in
`increases (linear)`, and is `partial_hill` if omitted.

| Type | `p₁` | `p₂` |
|------|------|------|
| `partial_hill`, `hill` | `half_max` | `hill_power` |
| `linear` | `signal_min` | `signal_max` |
| `heaviside` | `threshold` | empty |
| `identity` | empty | empty |

`(decreasing)` before the name of the signal reverses a `linear` or
`heaviside` signal. `(from 5.0)` after the name of a `partial_hill`, `hill`,
or `identity` signal is a [reference](@ref "References") of `5.0`, and
`(decreasing)` is then the direction of the reference.

## Reading and writing

[`readRules`](@ref) and [`writeRules`](@ref) use this format for a file whose
name ends in `.csv`. They need the [CSV](https://csv.juliadata.org/stable/)
package for it, which BehaviorRules does not load by itself:

```julia
using BehaviorRules, CSV

rules = readRules("cell_rules.csv")
writeRules("cell_rules.xml", rules)      # CSV to XML
writeRules("exported.csv", rules)
```

A CSV file holds less than an XML file. When writing one, the type of a rule,
its base value, its mediator, and its aggregators are written as comments, and a
nested mediator or aggregator as the rows of its signals. A constant, or a
transformer of anything but a named signal, has no row and is an error.
