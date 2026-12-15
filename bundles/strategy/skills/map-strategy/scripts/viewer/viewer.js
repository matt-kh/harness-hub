/* strategy.html viewer, inlined by render-strategy.py into the page's inline script; no build step.
   It reads the normalised map (the same object as strategy.json) from the JSON block
   #strategy-data and draws it with DOM calls only: createElement / createElementNS and
   textContent, never markup strings, never a network call (the page's CSP forbids them too).
   The renderer refuses this file if it contains a closing script or style tag or an HTML
   comment opener; cases-render.sh scans it for the forbidden sinks.

   Extension points (later views and controls plug in here, nothing else needs to move):
   - registerView(id, label, render): a view is a function (container, ctx) that draws into
     container and may return {tools: [elements], destroy: fn}; the nav bar lists the views in
     registration order and the first one is shown at start.
   - nodeFilters: functions (id, ctx) -> boolean; a node any filter rejects is dimmed in the
     path map (search and filters push a function here and call ctx.rerender()).
   - nodeDecorators: functions (id, element, ctx) that add classes to a drawn node (the critical
     path is one; a status toggle adds another).
   - globalTools: functions (ctx) -> element appended to the nav after the view's own tools
     (theme toggle, print).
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

  var views = [];
  var nodeFilters = [];
  var nodeDecorators = [];
  var globalTools = [];
  var detailSections = [];

  /* ------------------------------------------------------------ DOM helpers */
  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) { e.className = cls; }
    if (text !== undefined && text !== null) { e.textContent = String(text); }
    return e;
  }

  function svg(tag, attrs) {
    var e = document.createElementNS(SVG_NS, tag);
    Object.keys(attrs || {}).forEach(function (k) { e.setAttribute(k, String(attrs[k])); });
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

  // entries by id: {id, kind, item, phase?, label, title}; plus reverse links
  function buildIndex(m) {
    var byId = {};
    var coveredBy = {};
    var reliedBy = {};
    var dependents = {};
    var risksByStep = {};
    var assumptions = {};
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
    var critical = {};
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

  function renderPathMap(container, c) {
    var lay = c.model.layout;
    var worldW = lay.width * CELL_W + 2 * PAD;
    var worldH = lay.height * CELL_H + 2 * PAD;
    var canvas = svg("svg", {"class": "sm-canvas", tabindex: 0, role: "group",
      "aria-label": "Path map: drag to pan, wheel or + and - to zoom, 0 to reset, arrow keys to pan"});
    var world = svg("g", {"class": "sm-world"});
    canvas.appendChild(world);
    container.appendChild(canvas);

    var byId = {};
    lay.nodes.forEach(function (n) { byId[n.id] = n; });
    var edgeLayer = svg("g", {"class": "sm-edges"});
    var nodeLayer = svg("g", {"class": "sm-nodes"});
    world.appendChild(edgeLayer);
    world.appendChild(nodeLayer);
    lay.edges.forEach(function (e) {
      var p = edgePath(byId[e.from], byId[e.to]);
      var cls = (e.critical ? " is-critical" : "") +
        (c.nodeVisible(e.from) && c.nodeVisible(e.to) ? "" : " is-dimmed");
      var path = svg("path", {d: p.d, "class": "sm-edge sm-edge--" + e.kind + cls});
      var t = svg("title");
      t.textContent = e.from + " " + ARROW + " " + e.to + " (" + e.kind + (e.critical ? ", critical path" : "") + ")";
      path.appendChild(t);
      edgeLayer.appendChild(path);
      edgeLayer.appendChild(svg("path", {d: p.arrow, "class": "sm-arrow" + cls}));
    });
    lay.nodes.forEach(function (n) { nodeLayer.appendChild(drawNode(n, nodeBox(n), c)); });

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
      tools: [legend,
        button("+", "", function () { zoomCentre(1.2); }, "Zoom in"),
        button("−", "", function () { zoomCentre(1 / 1.2); }, "Zoom out"),
        button("Reset", "", fit, "Reset the zoom and fit the map")],
      destroy: function () { window.removeEventListener("resize", onResize); }
    };
  }

  registerView("path", "Path map", renderPathMap);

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
    drawHeader(ctx.model);
    document.addEventListener("keydown", function (ev) {
      if (ev.key === "Escape" && ctx.state.selected !== null) { ev.preventDefault(); ctx.select(null); }
    });
    showView(views[0].id);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start);
  } else {
    start();
  }
}());
