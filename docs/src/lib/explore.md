```@meta
CollapsedDocStrings = true
```

# Exploring rules

What a rule says and does, away from a simulation: its printed form, its
value at signal values you choose, a page for the browser, and plots.

A rule may leave its base value and max responses to the simulator.
[`evaluateBehavior`](@ref) fills in placeholders for them and lets you replace
them per call; [`evaluateRule`](@ref) evaluates a rule as a simulator does. Both
are on the page [Rules as a tree](tree.md).

## As text

Rules print themselves in full at the REPL and with `display`, so this prints
every rule of a file:

```julia
display(readRules("cell_rules.xml"))
```

A [`BehaviorRule`](@ref) is a box with its mediator and the signals of each side:

```jldoctest; setup = :(using BehaviorRules)
julia> BehaviorRule("cycle entry", Mediator(; decreasing=Branch([PartialHill("pressure", 0.5, 4)], 0.0), increasing=Branch([PartialHill(Reference("oxygen", 5), 21.5, 4)], 3.0)))
Setter of cycle entry:
########################################################################
#  decreasing_dominant mediator (min ≤ base ≤ max) = (0 ≤ base ≤ 3)    #
#  ----------------------------------------------------------------    #
#  > Decreasing signal                                                 #
#  multivariate_hill aggregator with 1 signal:                         #
#    [1] Partial Hill on pressure with γ=0.5 and n=4                   #
#                                                                      #
#  > Increasing signal                                                 #
#  multivariate_hill aggregator with 1 signal:                         #
#    [1] Partial Hill on increasing oxygen from 5 with γ=16.5 and n=4  #
########################################################################
```

`base` in place of a number is the behavior's value for the cell type, which the
rule leaves to the simulator. `γ` is the half max and `n` the Hill power; for a
signal `from` a reference, `γ` is the distance from the reference to the half max.

A [`BehaviorRuleset`](@ref) prints its cell type and then each of its rules, and
[`Rules`](@ref) prints each of its rulesets.

A simulator that knows the cell type's value can have it printed in place of
`base`, as the `:base` of an `IOContext`:

```jldoctest; setup = :(using BehaviorRules)
julia> rule = BehaviorRule("cycle entry", Mediator(; decreasing=Branch([PartialHill("pressure", 0.5, 4)], 0.0)));

julia> show(IOContext(stdout, :base => 1.5), MIME("text/plain"), rule)
Setter of cycle entry:
#######################################################################
#  decreasing_dominant mediator (min ≤ base ≤ max) = (0 ≤ 1.5 ≤ 1.5)  #
#  -----------------------------------------------------------------  #
#  > Decreasing signal                                                #
#  multivariate_hill aggregator with 1 signal:                        #
#    [1] Partial Hill on pressure with γ=0.5 and n=4                  #
#######################################################################
```

It is the same `base` that [`evaluateRule`](@ref) takes, and a base value of the
rule itself is printed instead if there is one. It applies to one rule:
a ruleset and [`Rules`](@ref) ignore it.

To print the full form to an `io`, call `show(io, MIME("text/plain"), rule)`.
`print`, `string`, and `show(io, rule)` give one line instead, as does a list of
rules:

```jldoctest; setup = :(using BehaviorRules)
julia> print(BehaviorRule("cycle entry", Mediator(; increasing=Branch([PartialHill("oxygen", 10, 2)], 3.0))))
BehaviorRule("cycle entry", setter, 1 increasing signal)
```

## In the browser

[`exportInteractiveHTML`](@ref) writes one HTML file with every rule of a
file. It plots a rule against one signal as a line or two signals as a
heatmap, and has inputs for the parameters of each signal, the base value, and
the max responses. Its **Save XML** button downloads the rules with the edits.

```julia
exportInteractiveHTML("explorer.html", "cell_rules.xml")
```

The page plots signals that transform one named signal. A rule with any other
signal, or with a `custom` mediator or aggregator, shows a message in place of
the plot, and **Save XML** leaves such a signal out of the file.

## With Plots.jl

With [Plots](https://docs.juliaplots.org/stable/) loaded, a
[`BehaviorRule`](@ref) can be plotted. `vary` names one signal for a line or
two for a heatmap:

```julia
using BehaviorRules, Plots

rule = readRules("cell_rules.xml")[1].rules[1]
plot(rule; vary="oxygen")
plot(rule; vary=("oxygen", "pressure"), signal_ranges=Dict("oxygen" => (0, 40)), fixed=Dict("damage" => 0.2))
```

`signal_ranges` sets the range of a signal that varies, and `fixed` the value
of one that does not; by default both come from the parameters of the signal.
`n` is the number of points along each axis, and `b_min`, `b_base`, and
`b_max` are as in [`evaluateBehavior`](@ref). The recipe loads with
RecipesBase, which Plots brings with it.

## API

```@autodocs
Modules = [BehaviorRules]
Pages = ["html.jl"]
```

## Sweeps

The functions behind the plot recipe, which evaluate a rule over a grid of one or
two of its signals, for a plot of your own. They are not exported.

```@autodocs
Modules = [BehaviorRules]
Pages = ["sweep.jl"]
```
