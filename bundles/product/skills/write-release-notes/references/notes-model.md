# Release-notes model (the judgement JSON)

The model writes this file; `render-release-notes.py` validates it (the shared `shape_check`
validator, then the checks below) and is the only way the notes are produced. Everything that
can be decided by a rule is decided by the renderer: section placement, order of sections,
links, the footer, the closing-keyword rewrite. The model writes only words: a title, one-line
summaries, highlight sentences and reasons.

```json
{
  "title": "Example 1.1.0",
  "range": {"since": "v1.0.0", "until": "now"},
  "highlights": ["Export your data as CSV from every report."],
  "items": [
    {"ref": "#10", "summary": "Export any report as a CSV file."},
    {"ref": "#13", "summary": "Dependencies are up to date.", "category": "chore"}
  ],
  "omitted": [
    {"ref": "#15", "reason": "internal refactor with no user-facing change"}
  ],
  "status": {
    "in_progress": [{"ref": "#20", "summary": "PDF export is in review."}],
    "blocked": [{"ref": "#30", "summary": "The payments sandbox is down."}]
  }
}
```

| key | shape | rule |
|---|---|---|
| `title` | one line | the document title, e.g. the version |
| `range.since`, `range.until` | one line each | equal to the facts' `range.since` and `range.until` (`"now"` when the facts have none); a stale model is refused |
| `highlights` | list of one-line strings, may be empty | at most three sentences a reader should not miss |
| `items[].ref` | one line | a `ref` from `facts.items` (`#12` GitHub PR, `!12` GitLab MR), each once |
| `items[].summary` | one line, not blank | user-facing: what changed for the user, not how; no closing keyword |
| `items[].category` | optional, one line | a configured label, used only when the item's own labels place it nowhere; an unknown label is fine (the item goes under "Other changes") |
| `omitted[]` | optional, `{ref, reason}` | fact items left out on purpose, each with a one-line reason; shown in the preview, never in the notes |
| `status` | only with `--status-update` | `in_progress[]` refs from `facts.open`, `blocked[]` refs from `facts.blocked`, each `{ref, summary}`; either list may be empty |

No other keys are accepted. Every fact item is either in `items` or in `omitted`.

## Placement (renderer)

An item goes under the first entry of `product.release_notes.categories` (config order) whose
`label` is on the MR/PR, on a linked issue, or is a linked Jira issue's type (`Story`, `Bug`).
Only when none matches does the model's `category` count; otherwise "Other changes". Items keep
the model's order inside a section. Each line ends with the linked ref of the MR/PR and the
bare mentions of its linked issues: `- Summary ([#10](url), #5)`.

## Closing keywords

`close`, `closes`, `closed`, `fix`, `fixes`, `fixed`, `resolve`, `resolves`, `resolved`
(any case, an optional colon) followed by `#N`, `owner/repo#N`, an issue or MR/PR URL or a
Jira-style key are refused by `--check`; write the bare reference. Without `--check` the
renderer rewrites them to the bare reference and lists each rewrite in the preview. A word that
only looks like a Jira key after a keyword (`Fixed UTF-8 decoding`) counts too: rephrase it
(`UTF-8 decoding works again`).

## What `--check` refuses

- a shape mismatch: a missing or unknown key, a blank or multi-line string, a wrong type;
- a range different from the facts;
- a `ref` not in the facts, or listed twice (`items` and `omitted` together);
- a fact item in neither `items` nor `omitted`;
- a closing keyword in any text;
- `status` without `--status-update`, or `--status-update` with facts gathered without it;
- facts that carry an error (the facts script's message names the fix).
