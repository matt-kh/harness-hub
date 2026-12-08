# PRD model (the judgement JSON), `"prd_model": 1`

The model writes this file; `render-prd.py` validates it (the shared `shape_check` validator,
then the config-aware checks below) and is the only way the PRD is produced. Everything a rule
can decide is decided by the renderer: section order, headings, where open questions go, gap
markers, links, the footer, the closing-keyword rewrite. The model writes only words.

**This shape is a contract.** `/plan-epic` reads it to break a PRD into tickets, so it is
stable and versioned: `prd_model` is `1`. A change that removes or renames a key, or changes
its meaning, is a new version (`2`) and both skills change together; adding an optional key is
not. The canonical document is `scripts/tests/fixtures/prd-model-v1.json`; `/plan-epic`'s suite
copies it, so changing that file changes the contract.

```json
{
  "prd_model": 1,
  "title": "CSV export for reports",
  "slug": "csv-export",
  "summary": "Report users can export any report as a CSV file.",
  "sections": {
    "problem": {"body": "Users copy tables by hand and the number formats break (PROJ-123)."},
    "users": {"body": "", "items": ["Finance analysts", "Team leads"]},
    "success_metrics": {"body": ""}
  },
  "open_questions": [
    {"question": "Which signal says the export works?", "section": "success_metrics"},
    {"question": "Must an export respect row-level permissions?"}
  ],
  "sources": [
    {"ref": "PROJ-123", "title": "CSV export for reports", "url": "https://jira.example.com/browse/PROJ-123"}
  ]
}
```

| key | shape | rule |
|---|---|---|
| `prd_model` | the number `1` | required; a missing key, `2`, `"1"` or `1.0` is refused |
| `title` | one line | the document title |
| `slug` | one line, `^[a-z0-9][a-z0-9-]{0,60}$` | the file name of `docs/prd/<slug>.md`; refused even without `--check` |
| `summary` | text, not blank | two or three sentences: what and for whom |
| `sections` | object keyed by section id | each id one of `product.prd_sections`; a section left out counts as empty |
| `sections.<id>.body` | text, may be empty or multi-line | the section's prose, as the input says it |
| `sections.<id>.items` | optional list of one-line strings | bullet points after the body |
| `open_questions[]` | `{question, section?}` | what the input and the user did not settle; `section` names a configured id when the question stands for that section |
| `sources[]` | `{ref, title?, url?}` | everything the PRD was drafted from: a Jira key, `#N` / `owner/repo#N`, a document id; `url` is http(s). Free-text notes need no entry |

No other keys are accepted.

## Sections and gaps (renderer)

Sections are rendered in `product.prd_sections` order with their configured headings; a section
id not in the config is refused. A section is filled when its body or items are non-empty (the
`open_questions` section also when there are open questions). A **required** section must be
filled, or be named by an open question (`"section": "<id>"`); otherwise `--check` refuses it:
fill it from the input or the user's answer, never invent it. Gap markers in the PRD:

- `_Open: see the open questions._` — empty, named by an open question;
- `_Not covered yet._` — an optional section left empty;
- `_Missing: a required section with no input yet._` — only without `--check`.

Open questions are listed under the section with id `open_questions` when it is configured
(after that section's own body), else under a trailing "Open questions" heading; a question
with a `section` is prefixed with that section's heading.

## Facts (`--facts`)

With the facts of `prd-facts.sh`: facts carrying an error are refused, `repo_owns` is refused,
the fetched `source.ref` must be in `sources`, and the preview says whether
`docs/prd/<slug>.md` already exists (then it is replaced only after the user agrees) and
whether a Google Doc source carries the `agent-created` marker (else it is human-owned and
never written to).

## Closing keywords and mentions

The keyword set and the rewrite are the core `closing_rewrite` block
(`bundles/core/lib/closing_rewrite.py`, inlined), whose keywords are the gitlab guard's
(`CLOSE_RE` in `bundles/gitlab/guard.d/40-gitlab-closing.sh`; the unit tests and the suite fail
when the two drift), the same set as `/write-release-notes`: `close`, `fix`,
`resolve`, `implement` and their forms, in any case, with an optional colon and an optional
`issue(s)` word, followed by `#N`, `project#N`, `group/project#N`, an issue, MR/PR or work-item
URL, or a Jira-style key. `--check` refuses them in every text (title, summary, bodies, items,
questions, source titles); without `--check` they are rewritten to the bare reference and
listed in the preview. `@login` and `@group/team` are written as code so the PRD notifies
nobody when it lands in an issue or a PR/MR.

## What `--check` refuses

- a shape mismatch: a missing or unknown key, a blank or multi-line `title`/`slug`/item, a wrong
  type, `prd_model` other than `1`, `sections` not an object;
- a section id or an open question's `section` that is not configured;
- a required section that is empty and not named by an open question;
- a bad slug, a source `url` that is not http(s);
- a closing keyword in any text;
- with `--facts`: facts with an error, an owned repository, the fetched source not cited.
