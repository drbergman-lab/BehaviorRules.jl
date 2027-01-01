# The file format

Rules are stored as XML. This page describes format version 1.0, which
[`readRules`](@ref) reads and [`writeRules`](@ref) writes. A schema for
editors and `xmllint` is in the repository at
`schemas/behavior_rules-1.0.xsd`.

Every name is matched without regard to case, spaces, underscores, or
hyphens. An element that is not described here is skipped with a warning, as
is an attribute of the root.

## Structure

```xml
<behavior_rulesets version="1.0">
  <behavior_ruleset name="tumor">
    <behavior name="cycle entry">
      <type>setter</type>
      <mediator>decreasing_dominant</mediator>
      <base_value>0.001</base_value>
      <decreasing_signals>
        <aggregator>multivariate_hill</aggregator>
        <max_response>0</max_response>
        <signal name="pressure" type="hill">
          <half_max>0.5</half_max>
          <hill_power>4</hill_power>
        </signal>
      </decreasing_signals>
      <increasing_signals>
        <max_response>0.003</max_response>
        <signal name="oxygen" type="linear">
          <signal_min>5</signal_min>
          <signal_max>38</signal_max>
        </signal>
      </increasing_signals>
    </behavior>
  </behavior_ruleset>
</behavior_rulesets>
```

| Element or attribute | Meaning | If omitted |
|----------------------|---------|------------|
| `version` of the root | the format version of the file | `1.0` |
| `<behavior_ruleset name>` | the rules of one cell type | |
| `<behavior name>` | the rule for one behavior | |
| `<type>` of a behavior | `setter`, `accumulator`, or `attenuator` | `setter` |
| `<mediator>` | the name of the mediator | `decreasing_dominant` |
| `<base_value>` | the response with no signals | for a setter, the behavior's value for the cell type; for a rate, `0` |
| `<behavior_base>`, `<behavior_saturation>` | the values an accumulator or attenuator moves between | the behavior's value for the cell type; no saturation |
| `<decreasing_signals>`, `<increasing_signals>` | the signals that decrease or increase the behavior | no signals on that side |
| `<aggregator>` | the name of the aggregator of that side | `multivariate_hill` |
| `<max_response>` | the response when that side is fully on | the base value |

[The rules](@ref) gives the formulas behind the names. A mediator or an
aggregator named `custom` is a function of your own, which you pass to
[`bindRule`](@ref); see [Custom aggregators and mediators](@ref).

## Signals

A `<signal>` has a `type`, which is `partial_hill` if omitted.

| `type` | Children | If omitted |
|--------|----------|------------|
| `partial_hill`, `hill` | `<half_max>`, `<hill_power>`, optional `<reference>` | both are required |
| `linear` | `<signal_min>`, `<signal_max>`, optional `<type>` | both are required; `<type>` is `increasing` |
| `heaviside` (or `step`, `switch`) | `<threshold>`, optional `<type>` | required; `<type>` is `increasing` |
| `identity` | optional `<reference>` | |
| `constant` | `<value>` | required |
| `aggregator` | `<aggregator>` and any number of `<signal>` | `multivariate_hill` |
| `mediator` | `<mediator>`, `<base_value>`, `<decreasing_signals>`, `<increasing_signals>` | as for a behavior, but `<base_value>` is required |

The first five types transform one input. The input is either the raw signal
named by the `name` attribute, or one child `<signal>`, whose value is
transformed:

```xml
<signal type="hill">
  <half_max>0.5</half_max>
  <hill_power>2</hill_power>
  <signal type="aggregator">
    <aggregator>sum</aggregator>
    <signal name="pressure" type="identity"/>
    <signal name="contact with dead cell" type="identity"/>
  </signal>
</signal>
```

The names of raw signals are not interpreted here, except that
`grad(oxygen)`, for any substrate, is an error. PhysiCell allows that name.
Write `oxygen gradient` instead.

An `aggregator` signal with no signals is left out with a warning, as is a
transformer of one.

A signal with a `name` and a `constant` signal may each have
`<applies_to_dead>`, which is `0`, `1`, `false`, or `true`, and `false` if
omitted; see [Dead cells](@ref).

### References

A `<reference>` measures the input from a fixed value instead of from zero:

```xml
<signal name="oxygen" type="hill">
  <half_max>15</half_max>
  <hill_power>2</hill_power>
  <reference>
    <type>increasing</type>
    <value>5</value>
  </reference>
</signal>
```

The transformer acts on `oxygen - 5`, or on `5 - oxygen` for a `decreasing`
reference, and on `0` where that is negative. `<half_max>` is still a value of
the signal: the response above is half at an oxygen of 15. It must lie on the
side of the reference that the `<type>` names. In the tree this signal is
`Hill(Reference("oxygen", 5), 15, 2)`: the half-max is the same number in
both.

### The `id` attribute

Signals that would otherwise look the same within one parent, such as two
`heaviside` signals of the same raw signal with different thresholds, may
carry `id` attributes to tell them apart. [`writeRules`](@ref) adds them, and
[`readRules`](@ref) ignores them: signals are kept in the order of the file.

## Dead cells

The `<applies_to_dead>` of a raw signal or a constant says whether it applies
to dead cells. One that does not is not a signal when the cell is dead: a dead
cell follows the rule made of only the signals that apply, and a rule with none
does not act on it. A constant combined with a raw signal, such as an offset in
a `sum`, needs its own `<applies_to_dead>` to be part of the rule for a dead
cell. [`deadCellRule`](@ref) gives that rule.

## Versions

The format version is separate from the version of this package. A later
minor version, such as 1.1, only adds to the format, and a file of that
version is read with a warning. A later major version changes the meaning of
something, and a file of that version is an error.
