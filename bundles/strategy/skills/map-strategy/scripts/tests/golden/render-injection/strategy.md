# Strategy map: html-injection

A draft: the human chooses the option and decides priorities, dates and commitments.

## Goal

Export invoices </script><script>alert(1)</script> safely

## Current state

Finance pastes <!-- a comment --> and --> into the web view.
A second line with a line separator inside.

## End state

The page shows <img src=x onerror=alert(1)> as text & nothing runs.

### Success criteria

| id | criterion | measure | covered by |
|---|---|---|---|
| SC1 | Text stays text: </SCRIPT ><img src=x onerror=alert(1)> | no script runs from javascript:alert(1) or a paragraph separator | S2 |

## Constraints

- No <iframe src="//example.com"> or <link href="https://example.com/x.css">

## Options

| option | summary | effort | risk | pros | cons |
|---|---|---|---|---|---|
| **O1 Escape on render </style><b>bold</b> (recommended)** | Write <!-- and --> as data only. | S | low | text & markup stay apart | none known |
| O2 Strip tags | Drop anything that looks like <tag>. | S | medium | short | loses text |

Recommended: O1 Escape on render </style><b>bold</b>. The recommendation is the agent's; the choice is yours.

## Phases and steps

### P1 Prove <!-- escaping --> (now)

| step | title | deliverable | horizon | depends on | covers | relies on | exit criteria | next skill | rationale |
|---|---|---|---|---|---|---|---|---|---|
| S1 | javascript:alert(1) | a map whose text carries </script> | now | - | - | - | <img src=x onerror=alert(1)> is shown, not loaded | manual | Every text field is untrusted --> data. |
| S2 | Render </script><!-- | strategy.html | now | S1 | SC1 | - | the JSON block parses back to the map | `/work-ticket` | The page is the viewer's input & output. |

## Path map

Layers run left to right: goal, phases, steps by dependency, success criteria. Thick links are the critical path; dotted links show which criteria a step covers.

```mermaid
flowchart LR
  n__5Fgoal["Goal: Export invoices #60;/script#62;#60;script#62;alert(1)#60;/script#62;..."]
  n_P1["P1 Prove #60;!-- escaping --#62; (now)"]
  n_S1["S1 javascript:alert(1)"]
  n_S2["S2 Render #60;/script#62;#60;!--"]
  n_SC1["SC1 Text stays text: #60;/SCRIPT #62;#60;img src=x onerror=alert(1)#62;"]
  n__5Fgoal --> n_P1
  n_P1 --> n_S1
  n_S1 ==> n_S2
  n_S2 -.-> n_SC1
  classDef critical stroke-width:3px
  class n_S1,n_S2 critical
```

Critical path: S1 → S2

## Sources

- <a href="javascript:alert(1)">a link</a>

## Hand-off

| step | deliverable | next skill |
|---|---|---|
| S1 javascript:alert(1) | a map whose text carries </script> | manual |
| S2 Render </script><!-- | strategy.html | `/work-ticket` |

These commands are printed, not run: each starts only after your yes, and each skill keeps its own gates.

---

A strategy map is a draft written by an agent (map-strategy): the human chooses the option and decides priorities, dates and commitments; no hand-off command runs without your yes.
