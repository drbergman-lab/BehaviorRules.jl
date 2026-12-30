# The file format

Rules are stored as XML. This page describes format version 1.0, which
[`readRules`](@ref) reads and [`writeRules`](@ref) writes. A schema for
editors and `xmllint` is in the repository at
`schemas/behavior_rules-1.0.xsd`.

Every name is matched without regard to case, spaces, underscores, or
hyphens. An element that is not described here is skipped with a warning.

## Structure

```xml
<behavior_rulesets version="1.0" dead_cells="drop">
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
| `dead_cells` of the root | the policy for dead cells, `drop` or `zero_response`; see [Dead cells](@ref) | `drop` |
| `<behavior_ruleset name>` | the rules of one cell type | |
| `<behavior name>` | the rule for one behavior | |
| `<type>` of a behavior | `setter`, `accumulator`, or `attenuator` | `setter` |
| `<mediator>` | the name of the mediator | `decreasing_dominant` |
| `<base_value>` | the response with no signals | for a setter, the behavior's value for the cell type; for a rate, `0` |
| `<behavior_base>`, `<behavior_saturation>` | the values an accumulator or attenuator moves between | the behavior's value for the cell type; no saturation |
| `<decreasing_signals>`, `<increasing_signals>` | the signals that decrease or increase the behavior | no signals on that side |
| `<aggregator>` | the name of the aggregator of that side | `multivariate_hill` |
| `<max_response>` | the response when that side is fully on | the base value |

[The rules](@ref) gives the formulas behind the names.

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

An `aggregator` signal with no signals is left out with a warning, as is a
transformer of one.

A signal with a `name` may have `<applies_to_dead>`, which is `0`, `1`,
`false`, or `true`, and `false` if omitted.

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
`Hill(Reference("oxygen", 5), 10, 2)`, with the half-max as a distance from
the reference.

### The `id` attribute

Signals that would otherwise look the same within one parent, such as two
`heaviside` signals of the same raw signal with different thresholds, may
carry `id` attributes to tell them apart. [`writeRules`](@ref) adds them, and
[`readRules`](@ref) ignores them: signals are kept in the order of the file.

## Dead cells

Each raw signal says whether it applies to dead cells, and the `dead_cells`
attribute of the root says what happens to the signals that do not:

- `drop`: they are removed from the rule that a dead cell follows. A rule left
  with no signals does not act on a dead cell at all.
- `zero_response`: they contribute a response of `0`, and every rule still
  acts on a dead cell.

[`deadCellRule`](@ref) applies the policy to one rule.

## Versions

The format version is separate from the version of this package. A later
minor version, such as 1.1, only adds to the format, and a file of that
version is read with a warning. A later major version changes the meaning of
something, and a file of that version is an error.
