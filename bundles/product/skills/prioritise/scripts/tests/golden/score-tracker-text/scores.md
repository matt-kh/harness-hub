# Backlog scores (RICE)

Source: Jira (`text ~ "PROJ-1" ORDER BY Rank`). Reach per quarter; effort in person-weeks; RICE = reach x impact x confidence / effort.
5 item(s) in the facts, 4 scored, 1 skipped. Equal scores keep the tracker's order.

| # | Item | Title | Reach | Impact | Confidence | Effort | RICE | Priority now | Rationale |
|---|---|---|---|---|---|---|---|---|---|
| 1 | [PROJ-11](https://jira.example.com/browse/PROJ-11) | PROJ-9 rounding in totals | 1000 | 1 | 100% | 2 | 500.00 | #9 urgent | Every invoice shows the totals; the bug is reproduced. |
| 2 | [PROJ-10](https://jira.example.com/browse/PROJ-10) | Export reports as CSV | 400 | 2 | 80% | 4 | 160.00 | Medium | Report users copy tables by hand today. |
| 3 | [PROJ-13](https://jira.example.com/browse/PROJ-13) | Share \| link to a report | 200 | 2 | 80% | 2 | 160.00 | Low | Sharing was asked for in most customer calls this quarter; small change. |
| 4 | [PROJ-12](https://jira.example.com/browse/PROJ-12) | Audit log for exports | 50* | 3 | 50% | 6 | 12.50 | Medium | Needed by the compliance customers; their number of users is a guess. |

\* an assumption: no source for this input. Change it in the judgement and score again to re-rank.

## Skipped

- PROJ-14: Waiting on the design review; no reach estimate yet.

## Closing keywords rewritten to mentions

- facts PROJ-11 title: `Fix PROJ-9` -> `PROJ-9`
- facts PROJ-11 priority: `Fix #9` -> `#9`
- facts query: `fixes PROJ-1` -> `PROJ-1`
- facts warnings[0]: `closes #3` -> `#3`

## Warnings from the facts

- #3 was skipped

## Commands for the human

Rank, Priority, labels and milestones are your decisions (rule 77-product). The agent prints these and never runs them on its own initiative.

```sh
# Priority: pick each name yourself; the score does not decide it
jira set PROJ-11 priority '{"name":"<Priority>"}'
jira set PROJ-10 priority '{"name":"<Priority>"}'
jira set PROJ-13 priority '{"name":"<Priority>"}'
jira set PROJ-12 priority '{"name":"<Priority>"}'
# Rank: the jira CLI has no rank verb; drag the board backlog into the order above,
# then compare (a read):
jira search 'key in (PROJ-11, PROJ-10, PROJ-13, PROJ-12) ORDER BY Rank ASC' 4
```

---

Drafted by an agent (prioritise) from 5 backlog item(s) of Jira (`text ~ "PROJ-1" ORDER BY Rank`); the scores are a draft for the human, not a ranking: Rank, Priority and milestones stay the human's decision.
