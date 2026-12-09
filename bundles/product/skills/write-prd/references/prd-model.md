# PRD model (the judgement JSON), `"prd_model": 1`

The model writes this file; `render-prd.py` validates it (the shared `shape_check` validator,
then the config-aware checks below) and is the only way the PRD is produced. Everything a rule
can decide is decided by the renderer: section order, headings, where requirements and open
questions go, gap markers, links, the footer, the closing-keyword rewrite. The model writes
only words.

**This shape is a contract.** `/plan-epic` reads it to break a PRD into tickets, so it is
stable and versioned: `prd_model` is `1`. A change that removes or renames a key, or changes
its meaning, is a new version (`2`) and both skills change together; adding an optional key is
not (`requirements` is such a key). The canonical document is
`scripts/tests/fixtures/prd-model-v1.json`; `/plan-epic`'s suite copies it, so changing that
file changes the contract.

## Where `/plan-epic` finds the model

The renderer writes `prd.json`: the validated model as published (known sections only, text
stripped, closing keywords rewritten, `@mentions` as code, headings demoted, keys sorted, two-space
indent). Every publish target carries it:

| target | where the model is |
|---|---|
| file | `docs/prd/<slug>.json`, committed next to `docs/prd/<slug>.md` |
| Google Doc | the last section of the document: the heading `Machine-readable model (write-prd)` followed by a fenced `json` block holding `prd.json` (`prd-gdoc.md` is what `gdoc create` / `gdoc import` publish). Read it with `gdoc export <ID> --md`, then `render-prd.py --extract FILE` (or `-` for stdin), which prints the model normalised exactly like `prd.json` (Markdown backslash escapes a Docs export adds are undone) and fails when there is no appendix or the model does not fit `prd_model` 1 |
| scratch | `<out-dir>/prd.json` before publication |

The suite pins the round trip: render, extract from `prd-gdoc.md` (also with Docs-style escapes),
byte-identical to `prd.json`. `/plan-epic` validates what it reads against `prd_model` before
using it; a document edited by hand after publication may no longer extract.

The shape below (`PRD_MODEL_SHAPE`) and the appendix reader (`extract_model`) are one core block,
`prd_extract` (`bundles/core/lib/prd_extract.py`), inlined into `render-prd.py` and into
`/plan-epic`'s `render-epic.py` (`render-epic.py --read-prd`), so the writer and the reader of the
contract cannot drift; `sync_inline.py --check` fails a copy that does.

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
  "requirements": [
    {"id": "R1", "text": "Every report offers a CSV export", "acceptance": ["The CSV holds the rows the report shows"], "section": "goals"}
  ],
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
| `slug` | one line, `^[a-z0-9][a-z0-9-]{0,60}$` | the file name of `docs/prd/<slug>.{md,json}`; refused even without `--check` |
| `summary` | text, not blank | two or three sentences: what and for whom |
| `sections` | object keyed by section id | each id one of `product.prd_sections`; a section left out counts as empty |
| `sections.<id>.body` | text, may be empty or multi-line | the section's prose, as the input says it; no Markdown heading lines |
| `sections.<id>.items` | optional list of one-line strings | bullet points after the body |
| `requirements[]` | optional, `{id, text, acceptance?, section?}` | what the product must do, as the input asks for it: `id` `R1`, `R2`, … (unique), `text` one line, `acceptance` one-line criteria, `section` a configured id the requirement serves (e.g. `goals`) |
| `open_questions[]` | `{question, section?}` | what the input and the user did not settle; `section` names a configured id (not `open_questions`) when the question stands for that section |
| `sources[]` | `{ref, title?, url?}` | everything the PRD was drafted from: a Jira key, `#N` / `owner/repo#N`, a document id; `url` is http(s) without spaces, brackets or parentheses; `ref` holds no closing keyword. Free-text notes need no entry |

No other keys are accepted.

## Sections, requirements and gaps (renderer)

Sections are rendered in `product.prd_sections` order with their configured headings; a section
id not in the config is refused. The ids `requirements` and `sources` are reserved (the
renderer writes those headings itself). A section is filled when its body or items are non-empty
(the `open_questions` section also when there are open questions). A **required** section must
be filled, or be named by an open question (`"section": "<id>"`); otherwise `--check` refuses
it: fill it from the input or the user's answer, never invent it. Gap markers in the PRD:

- `_Open: see the open questions._` — empty, named by an open question;
- `_Not covered yet._` — an optional section left empty;
- `_Missing: a required section with no input yet._` — only without `--check`.

**Requirements** are rendered under their own `Requirements` heading after the configured
sections, one bullet each with the id in bold, the section it serves in italics and the
acceptance criteria as sub-bullets: `- **R1** Every report offers a CSV export _(Goals)_`.

Open questions are listed under the section with id `open_questions` when it is configured
(after that section's own body), else under a trailing "Open questions" heading after the
requirements; a question with a `section` is prefixed with that section's heading.

A Markdown heading line (`#` to `######` after at most three spaces) inside any text is refused
by `--check`: the renderer owns the headings, and a stray `##` would cut the document for
readers and for `--extract`. Without `--check` it is demoted to bold.

## Facts (`--facts`)

With the facts of `prd-facts.sh`: facts carrying an error are refused, `repo_owns` is refused,
the fetched `source.ref` must be in `sources` (other cited sources are listed in the preview
under "Not fetched: confirm with the user"), and the preview says whether `docs/prd/<slug>.md`
already exists (then it is replaced only after the user agrees), and whether the checkout is on
its default branch. A `target` (facts gathered with `--target`) must be a Google Doc carrying
`agent_provenance=agent-created` whose export shows the write-prd footer or appendix; only then
does the preview offer `gdoc import`, otherwise it offers `gdoc create` and `--check` refuses
the target. A source document is never a publish target.

## Closing keywords and mentions

The keyword set and the rewrite are the core `closing_rewrite` block
(`bundles/core/lib/closing_rewrite.py`, inlined), whose keywords are the gitlab guard's
(`CLOSE_RE` in `bundles/gitlab/guard.d/40-gitlab-closing.sh`; the unit tests and the suite fail
when the two drift), the same set as `/write-release-notes`: `close`, `fix`,
`resolve`, `implement` and their forms, in any case, with an optional colon and an optional
`issue(s)` word, followed by `#N`, `project#N`, `group/project#N`, an issue, MR/PR or work-item
URL, or a Jira-style key. `--check` refuses them in every text (title, summary, bodies, items,
requirements, questions, source titles) and in source refs; without `--check` texts are
rewritten to the bare reference and listed in the preview. `@login` and `@group/team` are
written as code so the PRD notifies nobody when it lands in an issue or a PR/MR.

## What `--check` refuses

- a shape mismatch: a missing or unknown key, a blank or multi-line `title`/`slug`/item, a wrong
  type, `prd_model` other than `1`, `sections` not an object;
- a section id, an open question's or a requirement's `section` that is not configured, an open
  question naming `open_questions`;
- a required section that is empty and not named by an open question;
- a requirement id that is not `R<number>` or repeats;
- a Markdown heading line inside a text;
- a bad slug, a source `url` that is not http(s), a closing keyword in a source `ref`;
- a closing keyword in any text;
- with `--facts`: facts with an error, an owned repository, the fetched source not cited, a
  target that is not an agent-created write-prd document.
