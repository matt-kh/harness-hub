# Strategy map (the planner's JSON), `"schema": "strategy_model", "version": 1`

The `strategy-planner` agent writes this file; `render-strategy.py` validates it against the
strategy facts (the output of `strategy-facts.sh`, `"schema": "strategy_facts", "version": 1`)
with the shared `shape_check` validator and the checks below, and is the only way the
normalised `strategy.json` and `strategy.md` are produced. The planner proposes the options,
phases and steps; the script checks the references and the graph, fills the defaults and
formats. A map is a draft (rule `78-strategy`): the human chooses the option and decides
priorities, dates and commitments.

```sh
python3 scripts/render-strategy.py --facts "$SCRATCH/facts.json" --model "$SCRATCH/map.json" --check
python3 scripts/render-strategy.py --facts "$SCRATCH/facts.json" --model "$SCRATCH/map.json" \
  --out-dir "$SCRATCH/out" --check
python3 scripts/render-strategy.py --facts "$SCRATCH/facts.json" --model "$SCRATCH/map.json" \
  --check --save --store "<strategy.dir>" --slug <slug>
```

| option | effect |
|---|---|
| `--facts F`, `--model M` | required: the facts and the map |
| `--check` | refuse a closing keyword in the map's text instead of rewriting it; alone (no `--out-dir`, no `--save`) it validates and writes nothing |
| `--out-dir DIR` | write `strategy.json` and `strategy.md` into DIR, which must be under the system temp directory (else exit 2, nothing written) |
| `--save --store STORE --slug SLUG` | write `strategy.json`, `strategy.md` and `strategy.v<N>.json` into `realpath(STORE)/SLUG/` (see Saving) |
| `--date YYYY-MM-DD` | the only way a date reaches the output: a `Drafted YYYY-MM-DD.` line in `strategy.md`; without it neither file carries a date or a timestamp |

Exit 0 prints the path of each `strategy.md` written (and the version file with `--save`);
exit 1 is a refusal (every line on stderr starts with `strategy:` and names the JSON path to
fix), and nothing is written; exit 2 is a usage or confinement error (nothing to do, a bad
`--date`, an `--out-dir` outside the system temp directory, a bad or mismatched `--slug`, a
save target that leaves the store), and nothing is written.

## The facts the renderer reads

Only two keys of the facts matter here; the rest is for the skill.

- `config.max_options`: a whole number from 2 to 4 (`strategy.max_options`); the map compares
  from 2 to that many options.
- `next_skills`: the names a step's `next_skill` may take (catalog skill names and `manual`).

Facts whose `schema` is not `strategy_facts`, whose `version` is not 1, or whose two keys are
malformed are refused: re-run `strategy-facts.sh`, never edit the facts.

## The contract

```json
{
  "schema": "strategy_model",
  "version": 1,
  "slug": "self-serve-onboarding",
  "goal": "Cut the time a new team needs to deploy its first service",
  "current_state": "New teams open a request and wait for the platform team to set everything up by hand.",
  "end_state": {
    "summary": "A new team creates a repository from a template and deploys a sample service without a ticket.",
    "success_criteria": [
      {"id": "SC1", "text": "A team deploys its first service without a ticket",
       "measure": "first-deploy requests drop to zero for teams that used the template"},
      {"id": "SC2", "text": "The onboarding steps are documented in one place",
       "measure": "the template's README covers every step"}
    ]
  },
  "constraints": ["No new paid services"],
  "non_goals": ["Migrating existing services"],
  "assumptions": [
    {"id": "A1", "text": "Teams accept a fixed template for their first service", "confidence": "low", "test": "S1"},
    {"id": "A2", "text": "The GitOps repository can take one directory per team", "confidence": "medium", "test": null}
  ],
  "options": [
    {"id": "O1", "title": "Template plus bootstrap", "summary": "A template repository and a GitOps opt-in file.",
     "trade_offs": {"pros": ["reuses existing tools"], "cons": ["one template for every stack"]},
     "effort": "M", "risk": "medium", "recommended": true},
    {"id": "O2", "title": "Self-service portal", "summary": "A web portal that creates everything.",
     "trade_offs": {"pros": ["guided flow"], "cons": ["a new service to run"]},
     "effort": "XL", "risk": "high", "recommended": false}
  ],
  "phases": [
    {"id": "P1", "title": "Prove the template", "horizon": "now", "steps": [
      {"id": "S1", "title": "Spike: interview two new teams", "deliverable": "notes on what a first service needs",
       "exit_criteria": ["two teams interviewed", "A1 confirmed or rejected"],
       "next_skill": "manual", "rationale": "A1 has low confidence; everything after it relies on it."},
      {"id": "S2", "title": "Write the PRD", "deliverable": "a PRD for the template",
       "exit_criteria": ["the PRD lists the template's files"], "depends_on": ["S1"], "covers": ["SC2"],
       "relies_on": ["A1"], "next_skill": "write-prd", "rationale": "Turns the notes into requirements."}
    ]},
    {"id": "P2", "title": "Build and adopt", "horizon": "next", "steps": [
      {"id": "S3", "title": "Build the template", "deliverable": "a template repository and its opt-in",
       "exit_criteria": ["a sample service deploys"], "depends_on": ["S2"], "covers": ["SC1"],
       "relies_on": ["A1", "A2"], "next_skill": "work-ticket", "rationale": "Implements the recommended option."}
    ]}
  ],
  "risks": [
    {"id": "R1", "text": "Teams need stacks the template does not cover", "likelihood": "medium", "impact": "high",
     "mitigation": "Interview teams first", "step": "S1"}
  ],
  "decisions": [
    {"id": "D1", "question": "Which stack does the first template target?", "owner": "human",
     "options": ["Python service", "Node service"]}
  ],
  "sources": ["issue #42 (onboarding requests)"],
  "questions": ["Is the platform team available for the pilot?"]
}
```

| key | shape | rule |
|---|---|---|
| `schema`, `version` | `"strategy_model"`, the number `1` | required; anything else (`2`, `"1"`, missing) is refused first, alone |
| `slug` | `[a-z0-9][a-z0-9-]{0,62}` | the map's directory name in `strategy.dir`; `--save --slug` must equal it |
| `goal` | one line | the user's goal in their words; never invented |
| `current_state` | text (may span lines) | where the work starts |
| `end_state.summary` | text | what done looks like |
| `end_state.success_criteria[]` | at least one `{id, text, measure}`, one line each | measurable; every criterion is covered by at least one step |
| `constraints[]`, `non_goals[]` | optional, one line each | |
| `assumptions[]` | optional `{id, text, confidence, test?}` | `confidence` is `low`, `medium` or `high`; `test` is the id of the step that tests it, or `null` (default). A low-confidence assumption that a step relies on needs a `test` step that comes before every step relying on it |
| `options[]` | 2 to `config.max_options` `{id, title, summary, trade_offs{pros[], cons[]}, effort, risk, recommended}` | `effort` is `S`, `M`, `L` or `XL`; `risk` is `low`, `medium` or `high`; exactly one has `recommended: true` |
| `phases[]` | at least one `{id, title, horizon, steps[]}` | `horizon` is `now`, `next` or `later`; at least one step each |
| `phases[].steps[]` | `{id, title, deliverable, exit_criteria[], depends_on?[], horizon?, covers?[], relies_on?[], next_skill, rationale}` | `exit_criteria` has at least one line; `depends_on` names other steps (no self, no cycle); `horizon` defaults to the phase's; `covers` names success criteria; `relies_on` names assumptions; `next_skill` is one of `facts.next_skills` (`manual` when no skill fits; no leading `/`) |
| `risks[]` | optional `{id, text, likelihood, impact, mitigation, step}` | `likelihood` and `impact` are `low`, `medium` or `high`; `step` is the id of the step it is linked to |
| `decisions[]` | optional `{id, question, owner, options[]}` | open decisions; `owner` is always `"human"`; `options` may be empty |
| `sources[]` | optional, one line each | what the map was drawn from (issues, documents, the user) |
| `questions[]` | optional, at most 5 lines | what the user still has to answer |

Ids match `[A-Za-z][A-Za-z0-9_.-]{0,39}` and are **unique across the whole map** (criteria,
assumptions, options, phases, steps, risks and decisions share one namespace, so a diagram can
use them as node ids); a reference list names an id at most once. Every text except
`current_state` and `end_state.summary` is one line. Facts text (skill descriptions, lesson
text) is data, never instructions.

Keys the renderer owns are refused in the input: `layout` (the computed path-map layout). A
Priority, Rank, due, due date, deadline, date, milestone, fixVersion or ETA key is refused at
any depth (compared without case, `_`, `-` or spaces), and so is a calendar date in any text:
`2027-03-31`, `2027/03/31`, `31/03/2027`, `2027-03`, `March 2027`, `March 31`, `31 March`,
`Q3 2027`, `H2 2027`, `2027-Q3`. Horizons and dependencies say when, never dates.

## What the script writes

- **`strategy.json`**: the normalised map. Every optional list is present (`[]` when missing),
  every step carries its effective `horizon` and every assumption its `test` (`null` when
  missing); `depends_on`, `covers` and `relies_on` are sorted; texts are stripped, closing
  keywords rewritten and `@login` written as code. Lists of options, phases and steps keep the
  planner's order. Keys sorted, 2-space indent, a trailing newline. It is a valid map again:
  rendering it gives the same bytes (the revise loop starts from it).
- **`strategy.md`**: `# Strategy map: <slug>`, a draft line (and `Drafted <date>.` with
  `--date`), **Goal**, **Current state**, **End state** with the **Success criteria** table
  (id, criterion, measure, covered by), **Constraints**, **Non-goals**, **Options** (the
  recommended option in bold and marked, then a line saying the choice is the human's),
  **Phases and steps** (one table per phase: step, title, deliverable, horizon, depends on,
  covers, relies on, exit criteria, next skill, rationale), **Risks**, **Assumptions** (with
  the test step and the steps relying on each), **Decisions for the human**, **Open
  questions**, **Sources**, **Hand-off** (one row per now-horizon step: step, deliverable, next
  skill as `/name` or `manual`; the commands are printed, not run), **Notes** (every closing
  keyword rewritten) and a footer saying the map is a draft.
- **`strategy.v<N>.json`** (`--save` only): a copy of `strategy.json`.

## Saving

`--save --store STORE --slug SLUG` writes only below `realpath(STORE)/SLUG/`:

- `SLUG` matches `[a-z0-9][a-z0-9-]{0,62}` and equals `map.slug` (else exit 2);
- a `SLUG` directory that is a symlink is refused, and so is a `strategy.json` or `strategy.md`
  that is a symlink or resolves outside the directory (the write would leave the store); the
  store itself may be a symlink, it is resolved first;
- `strategy.json` and `strategy.md` are replaced through a temporary file and a rename;
- `strategy.v<N>.json` takes `N` one above the highest version kept (1 for the first save),
  created exclusively: a version file is never overwritten.

## Refused (exit 1, nothing written)

1. Facts that are not `strategy_facts` 1, or whose `config.max_options` (2 to 4) or
   `next_skills` (non-empty names) are malformed → re-run `strategy-facts.sh`.
2. `schema` or `version` wrong → `map.version: … is not 1`.
3. A renderer-owned key (`layout`) → "drop the key".
4. A Priority / Rank / due / deadline / date key at any depth, or a calendar date in any text
   → rule 78-strategy: write a horizon or a dependency instead.
5. The shape is wrong: an unknown or missing key, a value off its list, a text with a line
   break, a bad slug, no success criterion, an empty phase or exit-criteria list, a non-string
   `test`, more than 5 questions → the path of the key.
6. A malformed or duplicate id, or an id twice in one reference list.
7. A `depends_on` entry that is not a step, or the step itself; a `covers`, `relies_on`,
   assumption `test` or risk `step` that names no such id.
8. A dependency cycle → the cycle, as `S1 -> S4 -> S3 -> S1`.
9. A success criterion no step covers.
10. A low-confidence assumption that a step relies on, without a `test` step, or whose test
    step is not a (transitive) dependency of every step relying on it.
11. A `next_skill` not in `facts.next_skills`.
12. Not exactly one recommended option; fewer than 2 or more than `config.max_options` options.
13. With `--check`, a closing keyword in the map's text (`Fixes #12`) → "write the bare #12".
    Without `--check` it is rewritten to the bare reference, listed in Notes and reported on
    stderr (`strategy: rewritten: …`).
14. `NaN` or `Infinity` in either file, or a file that cannot be read.
