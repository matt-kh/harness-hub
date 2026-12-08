# RICE judgement (the model's JSON), `"rice_model": 1`

The model writes this file; `score.py` validates it against the facts (the shared `shape_check`
validator, then the checks below) and is the only way the scores, the order and the commands
are produced. The model estimates; the script computes, orders and formats. Nothing in it is a
decision: Rank, Priority, labels and milestones stay the human's (rule `77-product`).

```json
{
  "rice_model": 1,
  "model": "rice",
  "period": "quarter",
  "items": [
    {"ref": "PROJ-11", "reach": 1000, "impact": 1, "confidence": 1, "effort": 2,
     "rationale": "Every invoice shows the totals; the bug is reproduced."},
    {"ref": "PROJ-12", "reach": 50, "impact": 3, "confidence": 0.5, "effort": 6, "assumed": ["reach"],
     "rationale": "Needed by the compliance customers; their number of users is a guess."}
  ],
  "skipped": [
    {"ref": "PROJ-14", "reason": "Waiting on the design review; no reach estimate yet."}
  ]
}
```

| key | shape | rule |
|---|---|---|
| `rice_model` | the number `1` | required; anything else is refused |
| `model` | one line | the configured `product.prioritisation.model` (`rice`, the only model); any other value is refused, naming the configured one |
| `period` | one line | the period reach is counted over (`quarter`, `month`); the same for every item |
| `items[].ref` | a ref from `facts.items` | every fact item appears exactly once, in `items` or in `skipped`; an unknown, repeated or missing ref is refused |
| `items[].reach` | integer from 0 to 10^12 | people or events the item touches per `period` (users, accounts, requests); from the item, the user or usage data, never invented |
| `items[].impact` | `3`, `2`, `1`, `0.5` or `0.25` | massive, high, medium, low, minimal effect on each one reached |
| `items[].confidence` | `1`, `0.8` or `0.5` | high (data), medium (some evidence), low (a hunch); below `0.5` is a guess: skip the item instead |
| `items[].effort` | number ≥ 0.01 | person-weeks for the whole team (`0.5` is half a week; round smaller work up to `0.01`) |
| `items[].rationale` | one line, at most 160 characters | why these numbers, in the item's or the user's words; no closing keyword |
| `items[].assumed` | optional list of `reach`, `impact`, `confidence`, `effort` | the factors you could not source; they are marked `*` in the table so the human checks them first |
| `skipped[]` | `{ref, reason}`, the reason one line | an item you cannot score (no information, a duplicate, already done); listed under Skipped, never ranked |

Numbers are JSON numbers: `"2"` (a string), `true`, `NaN` and `Infinity` are refused, `80` is not a
confidence (write `0.8`).

## What the script does

- **Score**: RICE = reach × impact × confidence ÷ effort, shown with two decimals.
- **Order**: score descending; equal scores keep the order of `facts.items` (the order the
  tracker returned: the board rank for a Jira query ending in `ORDER BY Rank`, the listing order
  on GitHub), whatever order the judgement lists them in.
- **Table** (`scores.md`): rank, item (linked when the facts carry a URL), title, the four inputs
  (`*` on an assumption), the score, the current Priority (Jira) or milestone (GitHub) and the
  rationale. Then Skipped, the closing keywords rewritten, the facts' warnings, and **Commands
  for the human**: per ranked item `jira set KEY priority '{"name":"<Priority>"}'` and the rank
  order as a read (`jira search 'key in (…) ORDER BY Rank ASC' N`, N the number of rows; the jira CLI has no rank verb:
  the human drags the board), or `gh issue edit N -R owner/repo --add-label '<priority label>'`
  and `--milestone '<milestone>'`. They are printed with placeholders, never run by the agent on
  its own initiative: the score informs the decision, it does not make it.
- **`scores.json`**: `{rice_model, model, period, source{provider, project, query},
  ranked[{rank, ref, title, url, status, priority, milestone, reach, impact, confidence, effort,
  assumed, rationale, score}], skipped[{ref, reason}]}`.

## Refused (exit 1, nothing written)

- facts that do not fit the `prioritise-facts.sh` shape, carry an error, or `repo_owns: true` (the
  skill yields); a ref that is not a Jira key (`PROJ-123`) or `#N`, or a GitHub project that is not
  `owner/repo` (refs and the repository end up in the printed shell commands, which are also
  shell-quoted);
- `product.prioritisation.model` set to an unknown model (the doctor check `product-config`
  names the fix);
- a judgement that does not fit the shape (a missing or extra key, a string where a number
  belongs, a rationale with a line break), a `model` other than the configured one, a factor off
  its scale, an unknown, repeated or missing ref, a rationale over 160 characters, a score that is
  not a finite number;
- with `--check`, a closing keyword in a rationale, skip reason or period (`Fixes PROJ-9` →
  write the bare `PROJ-9`). Without `--check` it is rewritten to the bare reference and listed.
  A closing keyword in tracker text (a title, the query, a priority or milestone name, a facts
  warning) is always rewritten and listed, never refused; backticks in the query are dropped.
  `@login` is written as code.

Changing one input and scoring again is the intended loop: the human edits a number (or asks
the agent to), `score.py` re-ranks, and the inputs stay visible.
