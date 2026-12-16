/* strategy.html viewer, inlined by render-strategy.py into the page's inline script; no build step.
   It reads the normalised map (the same object as strategy.json) from the JSON block
   #strategy-data and draws it with DOM calls only: createElement / createElementNS and
   textContent, never markup strings, never a network call (the page's CSP forbids them too).
   The renderer refuses this file if it contains a closing script or style tag or an HTML
   comment opener; cases-render.sh scans it for the forbidden sinks.

   Views (nav bar, in this order; print lays them out one after the other):
   - Path map: the layout as inline SVG; pan, zoom, filters (phase, horizon, search) that dim
     the nodes that do not match, a step status shown as a mark on the node.
   - Options: one card per option (summary, pros, cons, effort, risk); the recommended one is
     highlighted and labelled, the choice stays the human's.
   - Risks: a 3 x 3 likelihood x impact matrix of focusable chips and a list below it; a chip or
     a list link opens the risk's step in the detail panel.
   - Assumptions: a board grouped by confidence (low, medium, high); each card lists the steps
     relying on it and its test step.

   Data contract: the strategy_model 1 object of strategy.json (references/strategy-model.md):
   slug, goal, current_state, end_state{summary, success_criteria[{id, text, measure}]},
   constraints[], non_goals[], options[{id, title, summary, trade_offs{pros[], cons[]}, effort,
   risk, recommended}], phases[{id, title, horizon, steps[{id, title, deliverable,
   exit_criteria[], depends_on[], horizon, covers[], relies_on[], next_skill, rationale}]}],
   assumptions[{id, text, confidence, test}], risks[{id, text, likelihood, impact, mitigation,
   step}] and layout{width, height, nodes[{id, kind, x, y}], edges[{from, to, kind, critical}],
   critical_path[]}. It reads nothing else.

   Browser state: only window.localStorage, under keys "strategy-map:<slug>:status" (step
   statuses, JSON) and "strategy-map:<slug>:theme"; every access sits in a one-line try block, so
   a page opened from disk with storage disabled keeps the values in memory for the visit.

   Extension points (later views and controls plug in here, nothing else needs to move):
   - registerView(id, label, render): a view is a function (container, ctx) that draws into
     container and may return {tools: [elements], destroy: fn}; the nav bar lists the views in
     registration order and the first one is shown at start.
   - printRenderers[id]: an optional function of the same shape drawn instead of the view's
     render in the print layout (the path map prints whole, without pan and zoom).
   - nodeFilters: functions (id, ctx) -> boolean; a node any filter rejects is dimmed in the
     path map; after a change call ctx.refreshNodes() (in place, keeps zoom and focus) or
     ctx.rerender().
   - nodeDecorators: functions (id, element, ctx) that add classes to a drawn node (the critical
     path is one; the step status adds another).
   - globalTools: functions (ctx) -> element appended to the nav after the view's own tools
     (theme, print).
   - detailSections: functions (entry, ctx) -> [elements] appended to the detail panel. */
(function () {
  "use strict";

  var SVG_NS = "http://www.w3.org/2000/svg";
  var CELL_W = 260;
  var CELL_H = 100;
  var NODE_W = 220;
  var NODE_H = 64;
  var PAD = 40;
  var LABEL_CHARS = 30;
  var ZOOM_MIN = 0.2;
  var ZOOM_MAX = 3;
  var ELLIPSIS = "…";
  var ARROW = "→";
  var LEVELS = ["low", "medium", "high"];
  var HORIZONS = ["now", "next", "later"];
  var STATUSES = [["todo", "To do"], ["doing", "Doing"], ["done", "Done"]];
  var STORE_PREFIX = "strategy-map:";

  var views = [];
  var nodeFilters = [];
  var nodeDecorators = [];
  var globalTools = [];
  var detailSections = [];
  var printRenderers = Object.create(null);

  /* ------------------------------------------------------------ DOM helpers */
  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) { e.className = cls; }
    if (text !== undefined && text !== null) { e.textContent = String(text); }
    return e;
  }

  // the only attribute names svg() sets: no event handler (on*), no href, src or xlink:href, so no
  // map text can become a link or a script (cases-render.sh pins this list)
  var SVG_ATTRS = ["aria-label", "class", "cx", "cy", "d", "data-from", "data-id", "data-to", "height", "r",
    "role", "rx", "ry", "tabindex", "transform", "width", "x", "y"];

  function svg(tag, attrs) {
    var e = document.createElementNS(SVG_NS, tag);
    Object.keys(attrs || {}).forEach(function (k) {
      if (SVG_ATTRS.indexOf(k) < 0) { throw new Error("svg(): attribute " + k + " is not in SVG_ATTRS"); }
      e.setAttribute(k, String(attrs[k]));
    });
    return e;
  }

  function clear(node) {
    while (node.firstChild) { node.removeChild(node.firstChild); }
  }

  function button(label, cls, onClick, title) {
    var b = el("button", "sm-btn" + (cls ? " " + cls : ""), label);
    b.type = "button";
    if (title) { b.title = title; b.setAttribute("aria-label", title); }
    b.addEventListener("click", onClick);
    return b;
  }

  function truncate(text, n) {
    var t = String(text).replace(/\s+/g, " ").trim();
    return t.length > n ? t.slice(0, n - 1).trimEnd() + ELLIPSIS : t;
  }

  function each(list, fn) { Array.prototype.forEach.call(list, fn); }

  /* ------------------------------------------------------------ browser storage (localStorage only)
     Every line that touches localStorage is a one-line try block (cases-render.sh checks it):
     storage may be disabled for file:// pages, and then the values live in `memory`. */
  var memory = Object.create(null);
  var storageOk = false;

  function storeKey(name) { return STORE_PREFIX + ctx.model.slug + ":" + name; }

  function storeGet(name) {
    var key = storeKey(name);
    var value = null;
    try { value = window.localStorage.getItem(key); } catch (e) { value = null; }
    if (value === null && Object.prototype.hasOwnProperty.call(memory, key)) { value = memory[key]; }
    return value;
  }

  function storeSet(name, value) {
    var key = storeKey(name);
    memory[key] = value;
    try { window.localStorage.setItem(key, value); } catch (e) { storageOk = false; }
  }

  function probeStorage() {
    var key = STORE_PREFIX + "probe";
    try { window.localStorage.setItem(key, "1"); window.localStorage.removeItem(key); return true; } catch (e) { return false; }
  }

  /* ------------------------------------------------------------ data */
  function readModel() {
    var block = document.getElementById("strategy-data");
    if (!block) { throw new Error("the page has no strategy-data block"); }
    var m = JSON.parse(block.textContent);
    if (!m || m.schema !== "strategy_model" || !m.layout) {
      throw new Error("the strategy-data block is not a rendered strategy map");
    }
    return m;
  }

  // entries by id: {id, kind, item, phase?, label, title}; plus reverse links. Every map keyed by an id
  // is made with Object.create(null), so an id such as constructor or toString never reads a prototype
  // member (the renderer refuses those ids too; cases-render.sh checks every index map here)
  function buildIndex(m) {
    var byId = Object.create(null);
    var coveredBy = Object.create(null);
    var reliedBy = Object.create(null);
    var dependents = Object.create(null);
    var risksByStep = Object.create(null);
    var assumptions = Object.create(null);
    byId._goal = {id: "_goal", kind: "goal", item: m, label: "Goal", title: m.goal};
    m.phases.forEach(function (ph) {
      byId[ph.id] = {id: ph.id, kind: "phase", item: ph, label: ph.id + " · " + ph.horizon, title: ph.title};
      ph.steps.forEach(function (st) {
        byId[st.id] = {id: st.id, kind: "step", item: st, phase: ph, label: st.id + " · " + st.horizon,
          title: st.title};
        st.covers.forEach(function (c) { (coveredBy[c] = coveredBy[c] || []).push(st.id); });
        st.relies_on.forEach(function (a) { (reliedBy[a] = reliedBy[a] || []).push(st.id); });
        st.depends_on.forEach(function (d) { (dependents[d] = dependents[d] || []).push(st.id); });
      });
    });
    m.end_state.success_criteria.forEach(function (c) {
      byId[c.id] = {id: c.id, kind: "criterion", item: c, label: c.id + " · success criterion", title: c.text};
    });
    m.assumptions.forEach(function (a) { assumptions[a.id] = a; });
    m.risks.forEach(function (r) { (risksByStep[r.step] = risksByStep[r.step] || []).push(r); });
    var critical = Object.create(null);
    m.layout.critical_path.forEach(function (id) { critical[id] = true; });
    return {byId: byId, coveredBy: coveredBy, reliedBy: reliedBy, dependents: dependents,
      risksByStep: risksByStep, assumptions: assumptions, critical: critical};
  }

  /* ------------------------------------------------------------ registry and app state */
  function registerView(id, label, render) {
    views.push({id: id, label: label, render: render});
  }

  var ctx = {
    model: null,
    index: null,
    state: {view: null, selected: null},
    select: null,
    rerender: null,
    refreshNodes: null,
    showView: null,
    nodeVisible: function (id) {
      return nodeFilters.every(function (f) { return f(id, ctx); });
    }
  };
  var mounted = null;   // {destroy?} of the shown view
  var lastFocus = null; // the element focused before the panel opened

  function showView(id) {
    var view = views.filter(function (v) { return v.id === id; })[0] || views[0];
    ctx.state.view = view.id;
    var main = document.getElementById("sm-main");
    if (mounted && mounted.destroy) { mounted.destroy(); }
    clear(main);
    var container = el("section", "sm-view");
    container.setAttribute("aria-label", view.label);
    main.appendChild(container);
    mounted = view.render(container, ctx) || {};
    drawNav();
  }
  ctx.showView = showView;

  function drawNav() {
    var nav = document.getElementById("sm-nav");
    clear(nav);
    var tabs = el("div", "sm-tabs");
    tabs.setAttribute("role", "tablist");
    views.forEach(function (v) {
      var b = button(v.label, "", function () { showView(v.id); });
      b.setAttribute("role", "tab");
      b.setAttribute("aria-selected", v.id === ctx.state.view ? "true" : "false");
      tabs.appendChild(b);
    });
    nav.appendChild(tabs);
    var tools = el("div", "sm-tools");
    ((mounted && mounted.tools) || []).forEach(function (t) { tools.appendChild(t); });
    globalTools.forEach(function (make) { tools.appendChild(make(ctx)); });
    nav.appendChild(tools);
  }

  ctx.rerender = function () { showView(ctx.state.view); };

  // re-apply the filters to the drawn nodes and edges without redrawing the map
  ctx.refreshNodes = function () {
    each(document.querySelectorAll(".sm-node"), function (n) {
      n.classList.toggle("is-dimmed", !ctx.nodeVisible(n.getAttribute("data-id")));
    });
    each(document.querySelectorAll("[data-from]"), function (e) {
      e.classList.toggle("is-dimmed",
        !(ctx.nodeVisible(e.getAttribute("data-from")) && ctx.nodeVisible(e.getAttribute("data-to"))));
    });
  };

  /* ------------------------------------------------------------ header */
  function drawHeader(m) {
    var header = document.getElementById("sm-header");
    var h1 = el("h1", "", m.goal);
    header.insertBefore(h1, header.firstChild);
    var steps = 0;
    m.phases.forEach(function (ph) { steps += ph.steps.length; });
    var rec = m.options.filter(function (o) { return o.recommended; })[0];
    var p = el("p", "sm-summary");
    p.appendChild(el("span", "", m.end_state.summary + " "));
    p.appendChild(el("span", "", m.phases.length + " phase" + (m.phases.length === 1 ? "" : "s") + ", " +
      steps + " step" + (steps === 1 ? "" : "s") + ", " + m.end_state.success_criteria.length +
      " success criteri" + (m.end_state.success_criteria.length === 1 ? "on" : "a") + ". "));
    if (rec) {
      p.appendChild(el("span", "", "Recommended: "));
      p.appendChild(el("strong", "", rec.id + " " + rec.title));
      p.appendChild(el("span", "", " (the choice is yours). "));
    }
    p.appendChild(el("span", "", "Critical path: " + m.layout.critical_path.join(" " + ARROW + " ") + "."));
    header.appendChild(p);
  }

  /* ------------------------------------------------------------ detail panel */
  function idLink(id) {
    var entry = ctx.index.byId[id];
    var b = el("button", "sm-link", entry ? id + " " + entry.title : id);
    b.type = "button";
    b.addEventListener("click", function () { ctx.select(id); });
    return b;
  }

  function section(title, body) {
    var frag = document.createDocumentFragment();
    frag.appendChild(el("h3", "", title));
    frag.appendChild(body);
    return frag;
  }

  function textSection(title, text) {
    return section(title, el("p", "", text));
  }

  function listSection(title, items, render) {
    if (!items.length) { return section(title, el("p", "sm-none", "none")); }
    var ul = el("ul");
    items.forEach(function (x) {
      var li = el("li");
      var r = render(x);
      if (typeof r === "string") { li.textContent = r; } else { li.appendChild(r); }
      ul.appendChild(li);
    });
    return section(title, ul);
  }

  function badge(text, cls) {
    return el("span", "sm-badge" + (cls ? " " + cls : ""), text);
  }

  function detailBody(entry) {
    var m = ctx.model;
    var idx = ctx.index;
    var out = [];
    var it = entry.item;
    if (entry.kind === "goal") {
      out.push(textSection("Goal", m.goal));
      out.push(textSection("Current state", m.current_state));
      out.push(textSection("End state", m.end_state.summary));
      out.push(listSection("Constraints", m.constraints, function (x) { return x; }));
      out.push(listSection("Non-goals", m.non_goals, function (x) { return x; }));
    } else if (entry.kind === "phase") {
      out.push(textSection("Horizon", it.horizon));
      out.push(listSection("Steps", it.steps, function (st) { return idLink(st.id); }));
    } else if (entry.kind === "criterion") {
      out.push(textSection("Criterion", it.text));
      out.push(textSection("Measure", it.measure));
      out.push(listSection("Covered by", idx.coveredBy[it.id] || [], idLink));
    } else {
      out.push(textSection("Rationale", it.rationale));
      out.push(textSection("Deliverable", it.deliverable));
      out.push(listSection("Exit criteria", it.exit_criteria, function (x) { return x; }));
      out.push(textSection("Horizon", it.horizon + " (phase " + entry.phase.id + " " + entry.phase.title + ")"));
      out.push(listSection("Depends on", it.depends_on, idLink));
      out.push(listSection("Needed by", idx.dependents[it.id] || [], idLink));
      out.push(listSection("Covers", it.covers, idLink));
      out.push(listSection("Relies on", it.relies_on, function (aid) {
        var a = idx.assumptions[aid];
        var span = el("span");
        span.appendChild(badge(a.confidence + " confidence", a.confidence === "low" ? "sm-badge--low" : ""));
        span.appendChild(document.createTextNode(aid + " " + a.text + (a.test ? " (tested by " + a.test + ")" : "")));
        return span;
      }));
      out.push(listSection("Risks", idx.risksByStep[it.id] || [], function (r) {
        return r.id + " " + r.text + " (likelihood " + r.likelihood + ", impact " + r.impact + "; mitigation: " +
          r.mitigation + ")";
      }));
      out.push(textSection("Next skill", it.next_skill === "manual" ? "manual (no skill fits; done by hand)"
        : "/" + it.next_skill + " (printed, never run without your yes)"));
    }
    detailSections.forEach(function (make) { (make(entry, ctx) || []).forEach(function (e) { out.push(e); }); });
    return out;
  }

  function openPanel(id) {
    var entry = ctx.index.byId[id];
    if (!entry) { return; }
    var panel = document.getElementById("sm-panel");
    if (panel.hidden) { lastFocus = document.activeElement; }
    clear(panel);
    var head = el("div", "sm-panel-head");
    var h2 = el("h2", "", (entry.kind === "goal" ? "" : entry.id + " ") + entry.title);
    h2.id = "sm-panel-title";
    h2.tabIndex = -1;
    head.appendChild(h2);
    head.appendChild(button("×", "", function () { ctx.select(null); }, "Close the details (Escape)"));
    panel.appendChild(head);
    var kind = el("p", "sm-kind");
    kind.appendChild(badge(entry.kind));
    if (ctx.index.critical[id]) { kind.appendChild(badge("critical path", "is-critical")); }
    panel.appendChild(kind);
    detailBody(entry).forEach(function (e) { panel.appendChild(e); });
    panel.setAttribute("aria-labelledby", "sm-panel-title");
    panel.hidden = false;
    h2.focus();
  }

  function closePanel() {
    var panel = document.getElementById("sm-panel");
    if (panel.hidden) { return; }
    panel.hidden = true;
    clear(panel);
    if (lastFocus && document.contains(lastFocus)) { lastFocus.focus(); }
    lastFocus = null;
  }

  ctx.select = function (id) {
    ctx.state.selected = id;
    if (id === null) { closePanel(); } else { openPanel(id); }
    var nodes = document.querySelectorAll(".sm-node");
    Array.prototype.forEach.call(nodes, function (n) {
      n.classList.toggle("is-selected", n.getAttribute("data-id") === id);
    });
  };

  // a node opened from another view can be shown on the map
  detailSections.push(function (entry, c) {
    if (c.state.view === "path") { return []; }
    var p = el("p", "sm-goto");
    p.appendChild(button("Show on the path map", "", function () {
      c.showView("path");
      c.select(entry.id);
    }));
    return [p];
  });

  /* ------------------------------------------------------------ step status (todo / doing / done) */
  var statuses = Object.create(null);  // step id -> "doing" | "done"; "todo" is the default and is not kept

  function loadStatuses() {
    var raw = storeGet("status");
    var parsed = {};
    try { parsed = JSON.parse(raw || "{}"); } catch (e) { parsed = {}; }
    statuses = Object.create(null);
    if (!parsed || typeof parsed !== "object") { return; }
    Object.keys(parsed).forEach(function (id) {
      var entry = ctx.index.byId[id];
      if (entry && entry.kind === "step" && (parsed[id] === "doing" || parsed[id] === "done")) {
        statuses[id] = parsed[id];
      }
    });
  }

  function statusOf(id) { return statuses[id] || "todo"; }

  function statusLabel(s) { return STATUSES.filter(function (x) { return x[0] === s; })[0][1]; }

  function decorateStatus(id, node) {
    each(node.querySelectorAll(".sm-status-mark"), function (m) { node.removeChild(m); });
    node.classList.remove("is-doing", "is-done");
    var base = node.getAttribute("data-label");
    if (base === null) { base = node.getAttribute("aria-label") || ""; node.setAttribute("data-label", base); }
    var s = statusOf(id);
    if (s === "todo") { node.setAttribute("aria-label", base); return; }
    node.classList.add("is-" + s);
    var mark = svg("circle", {"class": "sm-status-mark sm-status-mark--" + s, cx: NODE_W - 12, cy: 12, r: 6});
    var tip = svg("title");
    tip.textContent = "Status: " + statusLabel(s);
    mark.appendChild(tip);
    node.appendChild(mark);
    node.setAttribute("aria-label", base + " (status: " + statusLabel(s) + ")");
  }

  nodeDecorators.push(function (id, node, c) {
    if (c.index.byId[id] && c.index.byId[id].kind === "step") { decorateStatus(id, node); }
  });

  function setStatus(id, s) {
    if (s === "todo") { delete statuses[id]; } else { statuses[id] = s; }
    storeSet("status", JSON.stringify(statuses));
    each(document.querySelectorAll(".sm-node"), function (n) {
      if (n.getAttribute("data-id") === id) { decorateStatus(id, n); }
    });
  }

  detailSections.push(function (entry) {
    if (entry.kind !== "step") { return []; }
    var group = el("div", "sm-status");
    group.setAttribute("role", "group");
    group.setAttribute("aria-label", "Status of " + entry.id);
    var buttons = [];
    STATUSES.forEach(function (pair) {
      var b = button(pair[1], "sm-status-btn sm-status-btn--" + pair[0], function () {
        setStatus(entry.id, pair[0]);
        buttons.forEach(function (x) { x.setAttribute("aria-pressed", x === b ? "true" : "false"); });
      });
      b.setAttribute("aria-pressed", statusOf(entry.id) === pair[0] ? "true" : "false");
      buttons.push(b);
      group.appendChild(b);
    });
    var note = el("p", "sm-none", storageOk ? "Kept in this browser only (local storage); the map file is unchanged."
      : "Browser storage is unavailable, so the status lasts until the page is closed.");
    return [section("Status", group), note];
  });

  /* ------------------------------------------------------------ filters: phase, horizon, search */
  var filter = {phase: "", horizon: "", query: ""};
  var filterBar = null;

  function searchText(entry) {
    var it = entry.item;
    var parts = [entry.id, entry.title];
    if (entry.kind === "step") { parts.push(it.deliverable, it.rationale); }
    if (entry.kind === "criterion") { parts.push(it.text); }
    return parts.join("\n").toLowerCase();
  }

  // steps and phases match the phase and horizon filters; the goal and the success criteria are
  // the map's frame and stay lit for them; the search applies to every node
  nodeFilters.push(function (id, c) {
    var entry = c.index.byId[id];
    if (!entry) { return true; }
    if (entry.kind === "step" || entry.kind === "phase") {
      var phaseId = entry.kind === "step" ? entry.phase.id : entry.id;
      if (filter.phase && phaseId !== filter.phase) { return false; }
      if (filter.horizon && entry.item.horizon !== filter.horizon) { return false; }
    }
    if (filter.query && searchText(entry).indexOf(filter.query) < 0) { return false; }
    return true;
  });

  function filterActive() { return Boolean(filter.phase || filter.horizon || filter.query); }

  function makeSelect(label, choices, onChange) {
    var s = el("select", "sm-select");
    s.setAttribute("aria-label", label);
    choices.forEach(function (ch) {
      var o = el("option", "", ch[1]);
      o.value = ch[0];
      s.appendChild(o);
    });
    s.addEventListener("change", function () { onChange(s.value); });
    return s;
  }

  // built once and kept, so the controls keep their values and focus across redraws of the nav
  function getFilterBar() {
    if (filterBar) { return filterBar; }
    var m = ctx.model;
    var root = el("div", "sm-filters");
    root.setAttribute("role", "search");
    var count = el("span", "sm-count");
    count.setAttribute("aria-live", "polite");
    var phase = makeSelect("Filter by phase", [["", "All phases"]].concat(m.phases.map(function (ph) {
      return [ph.id, ph.id + " " + truncate(ph.title, 24)];
    })), function (v) { filter.phase = v; update(); });
    var horizon = makeSelect("Filter by horizon", [["", "All horizons"]].concat(HORIZONS.map(function (h) {
      return [h, h];
    })), function (v) { filter.horizon = v; update(); });
    var search = el("input", "sm-search");
    search.type = "search";
    search.placeholder = "Search";
    search.setAttribute("aria-label", "Search titles, deliverables, rationales and texts");
    search.addEventListener("input", function () { filter.query = search.value.trim().toLowerCase(); update(); });
    var clearBtn = button("Clear", "", function () {
      filter.phase = ""; filter.horizon = ""; filter.query = "";
      phase.value = ""; horizon.value = ""; search.value = "";
      update();
    }, "Clear the filters");
    clearBtn.disabled = true;
    function update() {
      ctx.refreshNodes();
      var total = 0;
      var lit = 0;
      m.phases.forEach(function (ph) {
        ph.steps.forEach(function (st) { total += 1; if (ctx.nodeVisible(st.id)) { lit += 1; } });
      });
      count.textContent = filterActive() ? lit + " of " + total + " steps match" : "";
      clearBtn.disabled = !filterActive();
    }
    root.appendChild(phase);
    root.appendChild(horizon);
    root.appendChild(search);
    root.appendChild(clearBtn);
    root.appendChild(count);
    filterBar = root;
    return root;
  }

  /* ------------------------------------------------------------ theme and print (global tools) */
  var themeSelect = null;

  function applyTheme(t) {
    if (t === "light" || t === "dark") { document.documentElement.setAttribute("data-theme", t); }
    else { document.documentElement.removeAttribute("data-theme"); }
  }

  globalTools.push(function () {
    if (themeSelect) { return themeSelect; }
    var current = storeGet("theme");
    themeSelect = makeSelect("Theme", [["system", "Theme: system"], ["light", "Theme: light"], ["dark", "Theme: dark"]],
      function (v) { applyTheme(v); storeSet("theme", v); });
    themeSelect.value = current === "light" || current === "dark" ? current : "system";
    return themeSelect;
  });

  globalTools.push(function () {
    return button("Print", "", function () { window.print(); }, "Print every view");
  });

  /* ------------------------------------------------------------ path map view */
  nodeDecorators.push(function (id, node, c) {
    if (c.index.critical[id]) { node.classList.add("is-critical"); }
  });

  function nodeBox(n) {
    return {x: PAD + n.x * CELL_W + (CELL_W - NODE_W) / 2, y: PAD + n.y * CELL_H + (CELL_H - NODE_H) / 2};
  }

  // an edge from the right side of A to the left side of B (A, B: grid nodes); one cubic Bezier
  // between neighbouring layers, and an edge spanning several layers runs along the gap between
  // two rows (a lane) so it never passes behind the boxes of the layers it skips
  function edgePath(a, b) {
    var pa = nodeBox(a);
    var pb = nodeBox(b);
    var sx = pa.x + NODE_W;
    var sy = pa.y + NODE_H / 2;
    var tx = pb.x - 6;
    var ty = pb.y + NODE_H / 2;
    var gap = CELL_W - NODE_W;
    var d;
    if (b.x - a.x <= 1) {
      var dx = Math.max(gap, (tx - sx) / 2);
      d = "M" + sx + " " + sy + " C" + (sx + dx) + " " + sy + " " + (tx - dx) + " " + ty + " " + tx + " " + ty;
    } else {
      var lane = PAD + (b.y >= a.y ? a.y + 1 : a.y) * CELL_H;
      var h = gap / 2;
      d = "M" + sx + " " + sy + " C" + (sx + h) + " " + sy + " " + (sx + h) + " " + lane + " " + (sx + gap) + " " +
        lane + " L" + (tx - gap + 6) + " " + lane + " C" + (tx - h) + " " + lane + " " + (tx - h) + " " + ty + " " +
        tx + " " + ty;
    }
    return {d: d, arrow: "M" + tx + " " + (ty - 5) + " L" + (tx + 6) + " " + ty + " L" + tx + " " + (ty + 5) + " Z"};
  }

  function drawNode(n, box, c) {
    var entry = c.index.byId[n.id];
    var full = entry.label + ": " + entry.title;
    var g = svg("g", {"class": "sm-node sm-node--" + n.kind, "data-id": n.id, tabindex: 0, role: "button",
      transform: "translate(" + box.x + " " + box.y + ")", "aria-label": full});
    var tip = svg("title");
    tip.textContent = full;
    g.appendChild(tip);
    g.appendChild(svg("rect", {width: NODE_W, height: NODE_H, rx: 8, ry: 8}));
    var meta = svg("text", {x: 12, y: 22, "class": "sm-node-meta"});
    meta.textContent = truncate(entry.label + (c.index.critical[n.id] ? " · critical" : ""), LABEL_CHARS + 4);
    g.appendChild(meta);
    var label = svg("text", {x: 12, y: 44});
    label.textContent = truncate(entry.title, LABEL_CHARS);
    g.appendChild(label);
    nodeDecorators.forEach(function (d) { d(n.id, g, c); });
    if (!c.nodeVisible(n.id)) { g.classList.add("is-dimmed"); }
    if (c.state.selected === n.id) { g.classList.add("is-selected"); }
    return g;
  }

  // the map's SVG without interaction: the world group holds edges and nodes in layout pixels
  function buildMap(c) {
    var lay = c.model.layout;
    var worldW = lay.width * CELL_W + 2 * PAD;
    var worldH = lay.height * CELL_H + 2 * PAD;
    var canvas = svg("svg", {"class": "sm-canvas", tabindex: 0, role: "group",
      "aria-label": "Path map: drag to pan, wheel or + and - to zoom, 0 to reset, arrow keys to pan"});
    var world = svg("g", {"class": "sm-world"});
    canvas.appendChild(world);
    var byId = Object.create(null);
    lay.nodes.forEach(function (n) { byId[n.id] = n; });
    var edgeLayer = svg("g", {"class": "sm-edges"});
    var nodeLayer = svg("g", {"class": "sm-nodes"});
    world.appendChild(edgeLayer);
    world.appendChild(nodeLayer);
    lay.edges.forEach(function (e) {
      var p = edgePath(byId[e.from], byId[e.to]);
      var cls = (e.critical ? " is-critical" : "") +
        (c.nodeVisible(e.from) && c.nodeVisible(e.to) ? "" : " is-dimmed");
      var path = svg("path", {d: p.d, "class": "sm-edge sm-edge--" + e.kind + cls, "data-from": e.from, "data-to": e.to});
      var t = svg("title");
      t.textContent = e.from + " " + ARROW + " " + e.to + " (" + e.kind + (e.critical ? ", critical path" : "") + ")";
      path.appendChild(t);
      edgeLayer.appendChild(path);
      edgeLayer.appendChild(svg("path", {d: p.arrow, "class": "sm-arrow" + cls, "data-from": e.from, "data-to": e.to}));
    });
    lay.nodes.forEach(function (n) { nodeLayer.appendChild(drawNode(n, nodeBox(n), c)); });
    return {canvas: canvas, world: world, worldW: worldW, worldH: worldH};
  }

  // print: the whole map scaled to the page width
  function printPathMap(container, c) {
    var map = buildMap(c);
    map.canvas.setAttribute("viewBox", "0 0 " + map.worldW + " " + map.worldH);
    map.canvas.setAttribute("class", "sm-canvas sm-canvas--print");
    map.canvas.removeAttribute("tabindex");
    container.appendChild(map.canvas);
    return {};
  }

  function renderPathMap(container, c) {
    var map = buildMap(c);
    var canvas = map.canvas;
    var world = map.world;
    var worldW = map.worldW;
    var worldH = map.worldH;
    container.appendChild(canvas);

    // pan and zoom: world transform translate(tx ty) scale(k)
    var view = {k: 1, tx: 0, ty: 0};
    function apply() {
      world.setAttribute("transform", "translate(" + view.tx + " " + view.ty + ") scale(" + view.k + ")");
    }
    function fit() {
      var r = canvas.getBoundingClientRect();
      var w = r.width || worldW;
      var h = r.height || worldH;
      view.k = Math.max(ZOOM_MIN, Math.min(1, w / worldW, h / worldH));
      view.tx = (w - worldW * view.k) / 2;
      view.ty = (h - worldH * view.k) / 2;
      apply();
    }
    function zoomAt(factor, px, py) {
      var k = Math.max(ZOOM_MIN, Math.min(ZOOM_MAX, view.k * factor));
      view.tx = px - (px - view.tx) * (k / view.k);
      view.ty = py - (py - view.ty) * (k / view.k);
      view.k = k;
      apply();
    }
    function zoomCentre(factor) {
      var r = canvas.getBoundingClientRect();
      zoomAt(factor, r.width / 2, r.height / 2);
    }

    var drag = null;
    var justDragged = false;  // the click that ends a drag selects nothing
    canvas.addEventListener("pointerdown", function (ev) {
      if (ev.button !== 0) { return; }
      justDragged = false;
      drag = {x: ev.clientX, y: ev.clientY, tx: view.tx, ty: view.ty, moved: false, id: ev.pointerId};
    });
    canvas.addEventListener("pointermove", function (ev) {
      if (!drag || ev.pointerId !== drag.id) { return; }
      var dx = ev.clientX - drag.x;
      var dy = ev.clientY - drag.y;
      if (!drag.moved && Math.abs(dx) + Math.abs(dy) < 4) { return; }
      if (!drag.moved) { drag.moved = true; canvas.setPointerCapture(ev.pointerId); canvas.classList.add("is-dragging"); }
      view.tx = drag.tx + dx;
      view.ty = drag.ty + dy;
      apply();
    });
    function endDrag(ev) {
      if (!drag || ev.pointerId !== drag.id) { return; }
      var moved = drag.moved;
      drag = null;
      canvas.classList.remove("is-dragging");
      if (moved) {
        justDragged = true;
        if (canvas.hasPointerCapture(ev.pointerId)) { canvas.releasePointerCapture(ev.pointerId); }
      }
    }
    canvas.addEventListener("pointerup", endDrag);
    canvas.addEventListener("pointercancel", endDrag);
    canvas.addEventListener("wheel", function (ev) {
      ev.preventDefault();
      var r = canvas.getBoundingClientRect();
      zoomAt(ev.deltaY < 0 ? 1.1 : 1 / 1.1, ev.clientX - r.left, ev.clientY - r.top);
    }, {passive: false});

    // selecting a node: click, or Enter / Space while it has focus
    function nodeOf(target) {
      var t = target;
      while (t && t !== canvas) {
        if (t.getAttribute && t.getAttribute("data-id") !== null) { return t; }
        t = t.parentNode;
      }
      return null;
    }
    canvas.addEventListener("click", function (ev) {
      if (justDragged) { justDragged = false; return; }
      var n = nodeOf(ev.target);
      if (n) { c.select(n.getAttribute("data-id")); }
    });
    canvas.addEventListener("keydown", function (ev) {
      var n = nodeOf(ev.target);
      if (n && (ev.key === "Enter" || ev.key === " ")) {
        ev.preventDefault();
        c.select(n.getAttribute("data-id"));
        return;
      }
      var step = 40;
      var handled = true;
      if (ev.key === "+" || ev.key === "=") { zoomCentre(1.2); }
      else if (ev.key === "-") { zoomCentre(1 / 1.2); }
      else if (ev.key === "0") { fit(); }
      else if (ev.key === "ArrowLeft") { view.tx += step; apply(); }
      else if (ev.key === "ArrowRight") { view.tx -= step; apply(); }
      else if (ev.key === "ArrowUp") { view.ty += step; apply(); }
      else if (ev.key === "ArrowDown") { view.ty -= step; apply(); }
      else { handled = false; }
      if (handled) { ev.preventDefault(); }
    });

    var onResize = function () { fit(); };
    window.addEventListener("resize", onResize);
    window.requestAnimationFrame(fit);
    apply();

    var legend = el("span", "sm-legend");
    legend.appendChild(el("span", "is-critical", "thick: critical path"));
    legend.appendChild(document.createTextNode("; dashed: covers a success criterion"));
    return {
      tools: [getFilterBar(), legend,
        button("+", "", function () { zoomCentre(1.2); }, "Zoom in"),
        button("−", "", function () { zoomCentre(1 / 1.2); }, "Zoom out"),
        button("Reset", "", fit, "Reset the zoom and fit the map")],
      destroy: function () { window.removeEventListener("resize", onResize); }
    };
  }

  registerView("path", "Path map", renderPathMap);
  printRenderers.path = printPathMap;

  /* ------------------------------------------------------------ options view */
  function renderOptions(container, c) {
    container.classList.add("sm-scroll");
    container.appendChild(el("p", "sm-intro", "The options the planner weighed. The recommended one is marked; " +
      "the choice is yours."));
    var grid = el("div", "sm-cards");
    c.model.options.forEach(function (o) {
      var card = el("article", "sm-card" + (o.recommended ? " is-recommended" : ""));
      card.setAttribute("aria-label", o.id + " " + o.title + (o.recommended ? " (recommended)" : ""));
      var head = el("div", "sm-card-head");
      head.appendChild(el("h2", "", o.id + " " + o.title));
      if (o.recommended) { head.appendChild(badge("Recommended", "sm-badge--rec")); }
      card.appendChild(head);
      card.appendChild(el("p", "", o.summary));
      var meta = el("p", "sm-card-meta");
      meta.appendChild(badge("effort " + o.effort));
      meta.appendChild(badge("risk " + o.risk, "sm-level--" + o.risk));
      card.appendChild(meta);
      [["Pros", o.trade_offs.pros], ["Cons", o.trade_offs.cons]].forEach(function (pair) {
        card.appendChild(el("h3", "", pair[0]));
        if (!pair[1].length) { card.appendChild(el("p", "sm-none", "none")); return; }
        var ul = el("ul");
        pair[1].forEach(function (x) { ul.appendChild(el("li", "", x)); });
        card.appendChild(ul);
      });
      grid.appendChild(card);
    });
    container.appendChild(grid);
    return {};
  }

  registerView("options", "Options", renderOptions);

  /* ------------------------------------------------------------ risks view */
  // low, medium or high from likelihood and impact together (the cell's colour)
  function severity(r) {
    var s = LEVELS.indexOf(r.likelihood) + LEVELS.indexOf(r.impact);
    return s <= 1 ? "low" : (s <= 2 ? "medium" : "high");
  }

  function riskChip(r, c) {
    var b = el("button", "sm-chip sm-level--" + severity(r), r.id + " " + truncate(r.text, 32));
    b.type = "button";
    b.title = r.id + " " + r.text + " (step " + r.step + ")";
    b.setAttribute("aria-label", r.id + ": " + r.text + "; likelihood " + r.likelihood + ", impact " + r.impact +
      "; opens step " + r.step);
    b.addEventListener("click", function () { c.select(r.step); });
    return b;
  }

  function renderRisks(container, c) {
    container.classList.add("sm-scroll");
    var risks = c.model.risks;
    if (!risks.length) {
      container.appendChild(el("p", "sm-empty", "No risks recorded in this map."));
      return {};
    }
    container.appendChild(el("p", "sm-intro", "Each risk sits in its likelihood and impact cell; select a chip to " +
      "open the step it is linked to."));
    var table = el("table", "sm-matrix");
    table.appendChild(el("caption", "", "Risks by likelihood (columns) and impact (rows)"));
    var thead = el("thead");
    var hr = el("tr");
    hr.appendChild(el("th", "sm-corner", "impact / likelihood"));
    LEVELS.forEach(function (l) {
      var th = el("th", "", l);
      th.setAttribute("scope", "col");
      hr.appendChild(th);
    });
    thead.appendChild(hr);
    table.appendChild(thead);
    var tbody = el("tbody");
    LEVELS.slice().reverse().forEach(function (imp) {
      var tr = el("tr");
      var th = el("th", "", imp);
      th.setAttribute("scope", "row");
      tr.appendChild(th);
      LEVELS.forEach(function (lik) {
        var td = el("td", "sm-cell sm-level--" + severity({likelihood: lik, impact: imp}));
        risks.filter(function (r) { return r.likelihood === lik && r.impact === imp; })
          .forEach(function (r) { td.appendChild(riskChip(r, c)); });
        tr.appendChild(td);
      });
      tbody.appendChild(tr);
    });
    table.appendChild(tbody);
    container.appendChild(table);

    container.appendChild(el("h2", "sm-subhead", "All risks"));
    var ul = el("ul", "sm-risk-list");
    risks.forEach(function (r) {
      var li = el("li");
      li.appendChild(el("strong", "", r.id + " " + r.text));
      li.appendChild(document.createTextNode(" (likelihood " + r.likelihood + ", impact " + r.impact +
        "). Mitigation: " + r.mitigation + ". Step: "));
      li.appendChild(idLink(r.step));
      ul.appendChild(li);
    });
    container.appendChild(ul);
    return {};
  }

  registerView("risks", "Risks", renderRisks);

  /* ------------------------------------------------------------ assumptions view */
  function renderAssumptions(container, c) {
    container.classList.add("sm-scroll");
    var all = c.model.assumptions;
    if (!all.length) {
      container.appendChild(el("p", "sm-empty", "No assumptions recorded in this map."));
      return {};
    }
    container.appendChild(el("p", "sm-intro", "Assumptions by confidence; a low-confidence one that a step relies " +
      "on is tested by an earlier step."));
    var board = el("div", "sm-board");
    LEVELS.forEach(function (level) {
      var items = all.filter(function (a) { return a.confidence === level; });
      var col = el("section", "sm-column sm-column--" + level);
      col.setAttribute("aria-label", level + " confidence");
      col.appendChild(el("h2", "", level + " confidence (" + items.length + ")"));
      if (!items.length) { col.appendChild(el("p", "sm-none", "none")); }
      items.forEach(function (a) {
        var card = el("article", "sm-card");
        card.appendChild(el("h3", "sm-card-title", a.id + " " + a.text));
        var relied = c.index.reliedBy[a.id] || [];
        card.appendChild(el("p", "sm-card-label", "Relied on by"));
        if (!relied.length) { card.appendChild(el("p", "sm-none", "no step")); } else {
          var ul = el("ul");
          relied.forEach(function (id) { var li = el("li"); li.appendChild(idLink(id)); ul.appendChild(li); });
          card.appendChild(ul);
        }
        card.appendChild(el("p", "sm-card-label", "Test step"));
        if (a.test) {
          var p = el("p");
          p.appendChild(idLink(a.test));
          card.appendChild(p);
        } else { card.appendChild(el("p", "sm-none", "no test step")); }
        col.appendChild(card);
      });
      board.appendChild(col);
    });
    container.appendChild(board);
    return {};
  }

  registerView("assumptions", "Assumptions", renderAssumptions);

  /* ------------------------------------------------------------ print: every view in sequence */
  var printed = [];

  function removePrint() {
    printed.forEach(function (r) { if (r.destroy) { r.destroy(); } });
    printed = [];
    var old = document.getElementById("sm-print");
    if (old) { old.parentNode.removeChild(old); }
    document.body.classList.remove("is-printing");
  }

  function buildPrint() {
    removePrint();
    var root = el("div", "sm-print");
    root.id = "sm-print";
    views.forEach(function (v) {
      var sec = el("section", "sm-print-section");
      sec.appendChild(el("h2", "sm-print-title", v.label));
      var body = el("div", "sm-print-body");
      sec.appendChild(body);
      root.appendChild(sec);
      printed.push((printRenderers[v.id] || v.render)(body, ctx) || {});
    });
    document.body.appendChild(root);
    document.body.classList.add("is-printing");
  }

  /* ------------------------------------------------------------ start */
  function start() {
    try {
      ctx.model = readModel();
      ctx.index = buildIndex(ctx.model);
    } catch (err) {
      var main = document.getElementById("sm-main");
      clear(main);
      main.appendChild(el("p", "sm-error", "The map could not be read: " + err.message));
      return;
    }
    storageOk = probeStorage();
    loadStatuses();
    applyTheme(storeGet("theme"));
    drawHeader(ctx.model);
    document.addEventListener("keydown", function (ev) {
      if (ev.key === "Escape" && ctx.state.selected !== null) { ev.preventDefault(); ctx.select(null); }
    });
    window.addEventListener("beforeprint", buildPrint);
    window.addEventListener("afterprint", removePrint);
    showView(views[0].id);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start);
  } else {
    start();
  }
}());
