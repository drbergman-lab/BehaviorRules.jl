export BehaviorRule, BehaviorRuleset, Rules

#=
What holds the signals of signals.jl: a rule for one behavior, the rules of
one cell type, and all the rules of a model.

    Rules                     everything in one file
    └─ BehaviorRuleset        one per cell type
       └─ BehaviorRule        one per behavior, holding a Mediator
=#

"""
    BehaviorRule(behavior::AbstractString, mediator::Mediator; type=:setter,
                 behavior_base=nothing, behavior_saturation=nothing)

The rule for one behavior of one cell type. `behavior` is the simulator's name
for it, such as `"cycle entry"`, and is not interpreted here.

`type` says what the mediator's value means:

- `:setter`: the value of the behavior.
- `:accumulator` or `:attenuator`: the rate at which the behavior moves, toward
  `behavior_saturation` when positive and toward `behavior_base` when negative.
  An omitted `base_value` of the mediator is then a rate of `0`, and an omitted
  `behavior_base` is the behavior's value for the cell type.

The two endpoints are checked by [`validateBehaviorEndpoints`](@ref).

Each shape of rule is its own type, so the rules of a cell type are held in a
`Vector{BehaviorRule}`, whose element type is abstract.
"""
struct BehaviorRule{T,M<:Mediator}
    behavior::String
    mediator::M
    behavior_base::Union{Nothing,Float64}
    behavior_saturation::Union{Nothing,Float64}
    function BehaviorRule(behavior::AbstractString, type::Union{Symbol,AbstractString}, mediator::Mediator,
                          behavior_base::Union{Nothing,Real}, behavior_saturation::Union{Nothing,Real})
        isempty(strip(behavior)) && throw(ArgumentError("A rule must name its behavior."))
        type = _kind(canonicalBehaviorType, behaviorTypes(), type, "behavior type")
        throwOnError(validateBehaviorEndpoints(String(type), behavior_base, behavior_saturation))
        return new{type,typeof(mediator)}(behavior, mediator, behavior_base, behavior_saturation)
    end
end
BehaviorRule(behavior::AbstractString, mediator::Mediator; type::Union{Symbol,AbstractString}=first(behaviorTypes()),
             behavior_base::Union{Nothing,Real}=nothing, behavior_saturation::Union{Nothing,Real}=nothing) =
    BehaviorRule(behavior, type, mediator, behavior_base, behavior_saturation)

"""
    BehaviorRuleset(cell_type::AbstractString, rules::Vector{BehaviorRule})

The rules of one cell type, at most one per behavior.
"""
struct BehaviorRuleset
    cell_type::String
    rules::Vector{BehaviorRule}
    function BehaviorRuleset(cell_type::AbstractString, rules::AbstractVector=BehaviorRule[])
        isempty(strip(cell_type)) && throw(ArgumentError("A ruleset must name its cell type."))
        return new(cell_type, convert(Vector{BehaviorRule}, rules))
    end
end

"""
    Rules(rulesets::Vector{BehaviorRuleset}; dead_cells=:drop)

All the rules of a model: one [`BehaviorRuleset`](@ref) per cell type, and the
`dead_cells` attribute of the file, `:drop` or `:zero_response`, which
[`deadCellRule`](@ref) explains. This is what [`readRules`](@ref) returns and
[`writeRules`](@ref) takes.

A `Rules` can be used as the list of its rulesets: `length(rules)`, `rules[1]`,
and `for ruleset in rules` all work.
"""
struct Rules
    rulesets::Vector{BehaviorRuleset}
    dead_cells::Symbol
    function Rules(rulesets::AbstractVector, dead_cells::Union{Symbol,AbstractString})
        return new(convert(Vector{BehaviorRuleset}, rulesets), _kind(canonicalDeadCellPolicy, deadCellPolicies(), dead_cells, "dead-cell policy"))
    end
end
Rules(rulesets::AbstractVector=BehaviorRuleset[]; dead_cells::Union{Symbol,AbstractString}=first(deadCellPolicies())) = Rules(rulesets, dead_cells)

Base.length(rules::Rules) = length(rules.rulesets)
Base.eltype(::Type{Rules}) = BehaviorRuleset
Base.iterate(rules::Rules, state...) = iterate(rules.rulesets, state...)
Base.getindex(rules::Rules, i) = rules.rulesets[i]
Base.firstindex(rules::Rules) = firstindex(rules.rulesets)
Base.lastindex(rules::Rules) = lastindex(rules.rulesets)
Base.keys(rules::Rules) = keys(rules.rulesets)
