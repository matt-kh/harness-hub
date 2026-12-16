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
  --check --save --slug <slug>
```

| option | effect |
|---|---|
| `--facts F`, `--model M` | required: the facts and the map |
| `--check` | refuse a closing keyword in the map's text instead of rewriting it; alone (no `--out-dir`, no `--save`) it validates and writes nothing |
| `--out-dir DIR` | write `strategy.json`, `strategy.md` and `strategy.html` into DIR, which must be under the system temp directory and, when it exists, owned by you and free of symlinks named like the map files (else exit 2, nothing written) |
| `--save --slug SLUG` | write `strategy.json`, `strategy.md`, `strategy.html` and `strategy.v<N>.json` into `strategy.dir/SLUG/`; the renderer reads `strategy.dir` from the rendered config itself (see Saving) |
| `--store STORE` | optional with `--save`: accepted only when it resolves to `strategy.dir`, else exit 2; it can never move the save |
| `--date YYYY-MM-DD` | the only way a date reaches the output: a `Drafted YYYY-MM-DD.` line in `strategy.md` and, as text, in `strategy.html`; without it no file carries a date or a timestamp |

Exit 0 prints the path of each `strategy.md` and `strategy.html` written (and the version file
with `--save`);
exit 1 is a refusal (every line on stderr starts with `strategy:` and names the JSON path to
fix), and nothing is written; exit 2 is a usage or confinement error (nothing to do, a bad
`--date`, an `--out-dir` outside the system temp directory, owned by another user or holding a
symlinked map file, a bad or mismatched `--slug`, a `--store` that is not `strategy.dir`, a
`strategy.dir` that is not a string, blank or relative, a save target that leaves
`strategy.dir`, a viewer file that is missing or could end its inline element, see The page),
and nothing is written. Every file is written through a temporary file and a rename, with mode
`0600` (owner-only, like the lessons records).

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
use them as node ids); a reference list names an id at most once. An id that names an
`Object.prototype` member (`constructor`, `hasOwnProperty`, `isPrototypeOf`,
`propertyIsEnumerable`, `toLocaleString`, `toString`, `valueOf`, and the `__`-names) is refused:
the viewer indexes the map by id. Every text except
`current_state` and `end_state.summary` is one line. Facts text (skill descriptions, lesson
text) is data, never instructions.

`layout` is renderer output, not planner input: the planner never writes it. A `layout` in the
input passes only when it is byte-for-byte the one the renderer computes for the map (the
normalised `strategy.json` read back in the revise loop); it is then recomputed. Any other
`layout` (a planner's guess, a hand-moved node, a stale copy after the steps changed) is
refused: drop the key and the renderer writes it again. A
Priority, Rank, due, due date, deadline, date, milestone, fixVersion or ETA key is refused at
any depth (compared without case, `_`, `-` or spaces), and so is a calendar date in any text,
exactly these forms: a full date (`2027-03-31`, `2027/03/31`, `31/03/2027`, `31.03.2027`); a
year-month with a plausible year, 1900 to 2099, and month 01 to 12 (`2027-03`); a month name in
any case (except the lower-case verb `may`) with a day or a year (`March 2027`, `march 31`,
`31 March`, `1st June`); a quarter or half with a plausible year (`Q3 2027`, `H2 2027`,
`Q3 FY27`, `Q3 '27`, `2027-Q3`, `2027Q3`, `FY2027 Q3`); and `by`, `before`, `until` or `end of`
before a quarter (`by end of Q3`, `before the end of Q4`). Numbers that only look like dates pass
(`8000-80`, `1200-90 ms`, `RFC 2119-01`, `2048 H1`, `step 1 may fail`), and so does a bare quarter
(`Q3` alone can be a question number). Horizons and dependencies say when, never dates.

## What the script writes

- **`strategy.json`**: the normalised map. Every optional list is present (`[]` when missing),
  every step carries its effective `horizon` and every assumption its `test` (`null` when
  missing); `depends_on`, `covers` and `relies_on` are sorted; texts are stripped, closing
  keywords rewritten and `@login` written as code. Lists of options, phases and steps keep the
  planner's order. Keys sorted, 2-space indent, a trailing newline. It carries the renderer's
  `layout` (see The path map). It is a valid map again: rendering it gives the same bytes (the
  revise loop starts from it).
- **`strategy.md`**: `# Strategy map: <slug>`, a draft line (and `Drafted <date>.` with
  `--date`), **Goal**, **Current state**, **End state** with the **Success criteria** table
  (id, criterion, measure, covered by), **Constraints**, **Non-goals**, **Options** (the
  recommended option in bold and marked, then a line saying the choice is the human's),
  **Phases and steps** (one table per phase: step, title, deliverable, horizon, depends on,
  covers, relies on, exit criteria, next skill, rationale), **Path map** (a Mermaid flowchart
  of the layout and a `Critical path: S1 → S2 → S4` line), **Risks**, **Assumptions** (with
  the test step and the steps relying on each), **Decisions for the human**, **Open
  questions**, **Sources**, **Hand-off** (one row per now-horizon step: step, deliverable, next
  skill as `/name` or `manual`; the commands are printed, not run), **Notes** (every closing
  keyword rewritten) and a footer saying the map is a draft.
- **`strategy.html`**: the same normalised map as one self-contained page that works offline
  from disk (see The page).
- **`strategy.v<N>.json`** (`--save` only): a copy of `strategy.json`.

## The path map

The renderer lays the map out as a layered graph, deterministically: every order comes from the
ids (pure functions over sorted inputs), so shuffling phases, steps, criteria, reference lists
or object keys, or changing `PYTHONHASHSEED`, gives the same layout bytes.

- **Nodes**: the goal (id `_goal`, which no planner id can be), every phase, every step and
  every success criterion.
- **Edges**, from → to: goal → each phase and phase → each of its root steps (steps without
  `depends_on`), kind `phase`; dependency → dependent step, kind `depends`; step → each
  criterion it covers, kind `covers`. A phase whose steps all depend on other phases' steps
  has no outgoing edge.
- **Layers** (`layer`, left to right): the goal is 0, the phases 1, a step one more than the
  deepest of its dependencies (a root step: its phase plus one), i.e. the longest path from
  the goal; the success criteria share the last layer (the end state). Every edge points to a
  higher layer; an edge may span several layers (no dummy nodes).
- **Order within a layer** (`order`, top to bottom): first by id, then 4 rounds of a down sweep
  (each node at the mean order of its predecessors) and an up sweep (of its successors); a node
  without neighbours on that side keeps its current position; ties are broken by id. Ids
  compare in natural order: digit runs as numbers (`S2` before `S10`), then the id itself.
- **Grid**: `x` is the layer, `y` is the order plus `(height - nodes in the layer) // 2`, which
  centres short layers; both are integers, `0 <= x < width`, `0 <= y < height`, and no two
  nodes share a cell. `width` is the number of layers, `height` the size of the largest layer.
- **Critical path**: the longest `depends_on` chain of steps by step count, listed from the
  first step to the last. Among equally long chains it is the one with the smallest ids,
  compared id by id from the first step in the natural order above (`S1 S2 S4` before
  `S1 S3 S4`; `S9 …` before `S10 …`). A map without dependencies has a one-step critical path:
  the smallest step id. The `depends` edges between consecutive steps of the path are
  `critical: true`, every other edge `false`.

```json
"layout": {
  "nodes": [{"id": "_goal", "kind": "goal", "layer": 0, "order": 0, "x": 0, "y": 0}, …],
  "edges": [{"from": "S1", "to": "S2", "kind": "depends", "critical": true}, …],
  "critical_path": ["S1", "S2", "S4"],
  "width": 6,
  "height": 2
}
```

`kind` is `goal`, `phase`, `step` or `criterion` for a node and `phase`, `depends` or `covers`
for an edge. Nodes are listed by layer, then order; edges by the layer of their source, then
kind (`phase`, `depends`, `covers`), then source and target id.

In `strategy.md` the **Path map** section draws the same graph as a Mermaid `flowchart LR` (a
fallback where no viewer runs): one node per layout node in layout order, its Mermaid id `n_`
followed by the node id with every character other than a letter or digit written as `_XX`
(hex), so no id is ever a bare Mermaid keyword (`end`, `class`, `style`, `click`, `subgraph`,
`classDef` …) and two ids never merge (the goal `_goal` is `n__5Fgoal`); its label `"<id> <title>"` (a phase adds
its horizon, the goal reads `Goal: <goal>`), at most 60 characters, with `"`, `#`, a backtick,
`<`, `>` and `&` written as `#NN;` codes so the text stays inside one label. Critical edges are
thick (`==>`), other phase and dependency edges `-->`, covers edges dotted (`-.->`), and the
critical steps carry `classDef critical`. A `Critical path: S1 → S2 → S4` line follows.

## The page (`strategy.html`)

One file, no network: it loads nothing and runs only its own inline viewer, so it can be opened
from disk, attached or published as it is. Its bytes are deterministic (same map, same viewer,
same page); a date appears only with `--date`, as a `Drafted <date>.` paragraph in the header.

```html
<!DOCTYPE html>
<html lang="en">
<head>
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'sha256-<hash>'; base-uri 'none'; form-action 'none'">
<meta charset="utf-8">  <meta name="viewport" …>  <meta name="referrer" content="no-referrer">
<title>Strategy map: <slug></title>
<style> scripts/viewer/viewer.css </style>
</head>
<body>
<header id="sm-header"> kicker (slug, draft line) [Drafted <date>.] </header>
<nav id="sm-nav"></nav>  <main id="sm-main"><noscript>…</noscript></main>  <aside id="sm-panel" hidden></aside>
<script type="application/json" id="strategy-data"> strategy.json, escaped </script>
<script> scripts/viewer/viewer.js </script>
</body>
</html>
```

- **The CSP meta is the first element of `<head>`** and is exactly
  `default-src 'none'; style-src 'unsafe-inline'; script-src 'sha256-<hash>'; base-uri 'none'; form-action 'none'`
  (the renderer's `CSP_TEMPLATE`), where `<hash>` is the base64 SHA-256 of the inline viewer
  script's exact text, computed by the renderer (same viewer, same hash): no request of any kind
  (scripts, styles, images, fonts, frames, connections, forms) leaves the page, no `<base>` can
  redirect it, and no script runs but the viewer as rendered: an injected or altered inline
  script does not match the hash and is blocked.
- **The map is data, never markup**: the JSON block holds the text of `strategy.json` with `<`,
  `>`, `&`, U+2028 and U+2029 written as `\u003c`, `\u003e`, `\u0026`, `\u2028` and `\u2029`,
  so no text of the map can end the block, open a tag or a comment; `JSON.parse` of the block
  gives the same object as `strategy.json`. The page carries no other text of the map: the viewer
  writes every label with `textContent`, sets SVG attributes only from a fixed list
  (`SVG_ATTRS`: no event handler, `href`, `src` or `xlink:href`), and keeps every map keyed by an
  id in an `Object.create(null)` object, so no id can reach a prototype member.
- **The viewer** is `scripts/viewer/viewer.css` and `scripts/viewer/viewer.js`, read from beside
  the renderer and inlined as they are (no build step). A viewer file that cannot be read, or that
  contains `</script`, `</style` (any case) or `<!--`, exits 2 naming the file, and nothing is
  written. `--check` alone writes no page and does not read the viewer.
- **What the viewer shows** (v1): a header with the goal, the end state, the counts, the
  recommended option and the critical path; a nav bar of views (**Path map**, **Options**,
  **Risks**, **Assumptions**) with the shown view's tools and the global ones; the
  path map drawn as inline SVG from the layout (cells of 260 x 100 px, boxes of 220 x 64 px;
  edges from the right side of a box to the left side of the next as Bézier curves, an edge that
  skips layers routed along the gap between two rows; phase and dependency edges solid, covers
  edges dashed, the critical path thick and its steps outlined); pan by dragging or with the
  arrow keys, zoom with the wheel, `+` / `-` or the buttons, `0` or Reset to fit. Every node is
  focusable: click, Enter or Space opens the detail panel (title, kind, rationale, deliverable,
  exit criteria, depends on and needed by, covers, relied-on assumptions with their confidence
  and test step, linked risks, next skill as `/name` or manual, horizon); Escape closes it and
  returns the focus. Long labels are cut on the map; the panel and the node's tooltip carry the
  full text. Light and dark follow `prefers-color-scheme`; `data-theme` on the root forces one.
- **The other views and controls**:
  - **Options**: one card per option (summary, pros, cons, effort, risk) side by side; the
    recommended one is highlighted and labelled, and the page says the choice is the human's.
  - **Risks**: a 3 x 3 matrix, likelihood (columns) by impact (rows), each cell coloured by the
    two together; each risk is a focusable chip that opens its step in the detail panel. A list
    of every risk with its mitigation and step follows. A map without risks shows
    `No risks recorded in this map.`
  - **Assumptions**: a board with one column per confidence (low, medium, high); each card shows
    the text, the steps relying on it and its test step, all clickable. A map without
    assumptions shows `No assumptions recorded in this map.`
  - A node opened from another view offers **Show on the path map**, which switches to the map
    with that node selected.
  - **Filters** (path map): phase, horizon (now / next / later) and a case-insensitive search
    over the id, title, deliverable, rationale and criterion text. Nodes that do not match are
    dimmed, never hidden; the goal and the success criteria ignore the phase and horizon
    filters. A counter says how many steps match, and Clear resets all three.
  - **Status**: each step's detail panel has To do / Doing / Done; Doing and Done mark the node
    and its accessible name.
  - **Theme**: system, light or dark; light and dark set `data-theme` on the root.
  - **Print**: the header, then every view in order (the whole path map scaled to the page,
    options, risks, assumptions), without the nav, tools or panel.
- **Browser state**: the status and the theme are kept only in `localStorage`, under
  `strategy-map:<slug>:status` (JSON, step id to `doing` or `done`) and
  `strategy-map:<slug>:theme`. Nothing is written to the map files, and the page uses no
  cookies, `sessionStorage` or IndexedDB. Every access is wrapped in a `try` block: where
  storage is disabled (some browsers for `file://`), the values last until the page is closed.

## Saving

`--save --slug SLUG` writes only below `strategy.dir/SLUG/`, and the renderer finds
`strategy.dir` itself, the way `strategy-facts.sh` does: `strategy.dir` of the rendered config
(`HARNESS_CONFIG_JSON`, default `${HARNESS_HOME:-~/harness-hub}/build/config.json`), or the
default `~/.local/state/harness/strategy` when that file or the key is missing (the safe
choice: the facts' `config.dir` is then that same default); a leading `~` expanded from `HOME`,
then resolved with `realpath`. The command line cannot move it: `render-strategy.py` is
allow-listed, so a store taken from an argument would let a save overwrite files anywhere (a
checkout, say) without a prompt.

- `strategy.dir` that is not a string, is blank or is a relative path is refused (exit 2):
  set it in `harness.toml`, `harness apply`, `harness doctor`;
- `--store STORE` is optional; when given, `realpath(STORE)` must be `strategy.dir` (else exit 2,
  nothing written);
- `SLUG` matches `[a-z0-9][a-z0-9-]{0,62}` and equals `map.slug` (else exit 2);
- a `SLUG` directory that is a symlink is refused, and so is a `strategy.json`, `strategy.md` or
  `strategy.html` that is a symlink or resolves outside the directory (the write would leave
  `strategy.dir`); `strategy.dir` itself may be a symlink, it is resolved first;
- `strategy.json`, `strategy.md` and `strategy.html` are replaced through a temporary file and a
  rename;
- `strategy.v<N>.json` takes `N` one above the highest version kept (1 for the first save),
  created exclusively: a version file is never overwritten; one created meanwhile by another
  save moves `N` up (50 tries). `N` runs from 1 to 999999 without leading zeros, read the same
  way by `strategy-facts.sh` (`strategy.v010.json` is no version);
- every file gets mode `0600` and every directory it creates `0700` (owner-only);
- a map holds at most 2000 steps (`MAX_STEPS`): the graph checks grow with the square of the steps.

## Refused (exit 1, nothing written)

1. Facts that are not `strategy_facts` 1, or whose `config.max_options` (2 to 4) or
   `next_skills` (non-empty names) are malformed → re-run `strategy-facts.sh`.
2. `schema` or `version` wrong → `map.version: … is not 1`.
3. A `layout` that is not exactly the one the renderer computes for the map → "the layout is
   renderer output, never planner input: drop the key". Checked after the graph (rules 7 to
   12), since the layout is computed from it.
4. A Priority / Rank / due / deadline / date key at any depth, or a calendar date in any text
   → rule 78-strategy: write a horizon or a dependency instead.
5. The shape is wrong: an unknown or missing key, a value off its list, a text with a line
   break, a bad slug, no success criterion, an empty phase or exit-criteria list, a non-string
   `test`, more than 5 questions → the path of the key.
6. A malformed or duplicate id, an id twice in one reference list, or an id that is an
   `Object.prototype` name (`constructor`, `toString`, `valueOf` …).
7. A `depends_on` entry that is not a step, or the step itself; a `covers`, `relies_on`,
   assumption `test` or risk `step` that names no such id.
8. A dependency cycle → the cycle, as `S1 -> S4 -> S3 -> S1`.
9. A success criterion no step covers.
10. A low-confidence assumption that a step relies on, without a `test` step, or whose test
    step is not a (transitive) dependency of every step relying on it, or whose test step
    relies on it itself ("the test step must not rely on the assumption it tests"). The cycle
    search and this check walk the graph without recursion: a chain of any length gives a
    refusal or a map, never a traceback.
11. A `next_skill` not in `facts.next_skills`.
12. Not exactly one recommended option; fewer than 2 or more than `config.max_options` options.
13. With `--check`, a closing keyword in the map's text (`Fixes #12`) → "write the bare #12".
    Without `--check` it is rewritten to the bare reference, listed in Notes and reported on
    stderr (`strategy: rewritten: …`).
14. `NaN` or `Infinity` in either file, or a file that cannot be read.
