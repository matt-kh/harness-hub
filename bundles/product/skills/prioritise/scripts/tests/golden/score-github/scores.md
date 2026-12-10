# Backlog scores (RICE)

Source: owner/repo open issues (milestone v1.4). Reach per month; effort in person-weeks; RICE = reach x impact x confidence / effort.
3 item(s) in the facts, 3 scored, 0 skipped. Equal scores keep the tracker's order.

| # | Item | Title | Reach | Impact | Confidence | Effort | RICE | Milestone now | Rationale |
|---|---|---|---|---|---|---|---|---|---|
| 1 | [#21](https://github.com/owner/repo/issues/21) | Bulk edit for tags | 300 | 1 | 80% | 1 | 240.00 | v1.4 | Tag edits are the top support request. |
| 2 | [#18](https://github.com/owner/repo/issues/18) | Keyboard shortcuts | 120 | 0.5 | 100% | 0.25 | 240.00 | v1.4 | Power users asked for it; a day of work. |
| 3 | [#15](https://github.com/owner/repo/issues/15) | Offline mode | 0* | 1 | 50% | 8* | 0.00 | v1.4 | No user has asked for it yet. |

\* an assumption: no source for this input. Change it in the judgement and score again to re-rank.

## Commands for the human

Rank, Priority, labels and milestones are your decisions (rule 77-product). The agent prints these and never runs them on its own initiative.

```sh
# Priority labels: pick or create the label yourself; the score does not decide it
gh issue edit 21 -R owner/repo --add-label '<priority label>'
gh issue edit 18 -R owner/repo --add-label '<priority label>'
gh issue edit 15 -R owner/repo --add-label '<priority label>'
# Milestones are a release decision
gh issue edit 21 -R owner/repo --milestone '<milestone>'
gh issue edit 18 -R owner/repo --milestone '<milestone>'
gh issue edit 15 -R owner/repo --milestone '<milestone>'
```

---

Drafted by an agent (prioritise) from 3 backlog item(s) of owner/repo open issues (milestone v1.4); the scores are a draft for the human, not a ranking: Rank, Priority and milestones stay the human's decision.
