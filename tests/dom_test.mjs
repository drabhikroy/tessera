// dom_test.mjs
/* The renderer is exercised against a simulated browser rather than a
   real one, so the suite runs anywhere Node runs and stays fast enough
   to sit in front of every push. What it cannot check is paint, which
   is why the appearance and full screen suites talk to a served page
   instead. */
// Loads the real renderer inside jsdom with a Shiny stub, feeds it the
// same wire format the server sends, and asserts on the resulting SVG.
// A map that silently draws nothing is the failure this guards against:
// the renderer is exercised end to end without a browser.

import { JSDOM } from "jsdom";
import { readFileSync } from "fs";
import assert from "assert";

const dom = new JSDOM(
  '<body><div id="map-host"></div></body>',
  { pretendToBeVisual: true, runScripts: "outside-only" }
);
const { window } = dom;

// Minimal Shiny stand in: handlers register, inputs record.
const handlers = {};
const inputs = {};
function makeShinyStub(handlers, inputs) {
  return {
    addCustomMessageHandler: (name, fn) => {
      // Shiny itself refuses a handler that does not take exactly one
      // argument, and the refusal throws, which aborts the rest of the
      // file. Reproducing that here is the whole point of this stub.
      if (typeof fn !== "function" || fn.length !== 1) {
        throw new Error(
          "handler must be a function that takes one argument: " + name);
      }
      handlers[name] = fn;
    },
    setInputValue: (name, value) => { inputs[name] = value; }
  };
}

window.Shiny = makeShinyStub(handlers, inputs);
window.matchMedia = () => ({ matches: true });

global.window = window;
global.document = window.document;

const code = readFileSync("www/graph.js", "utf8");
try {
  // layout.js is loaded first in the page and first here, so the live
  // layout control is exercised in the state a reader meets it in.
  window.eval(readFileSync("www/layout.js", "utf8"));
  window.eval(code);
  window.document.dispatchEvent(new window.Event("DOMContentLoaded"));
} catch (err) {
  console.log("FAIL the client script threw while loading: " + err.message);
  console.log("\nEverything defined below the throw never runs, which is " +
    "how a whole module can vanish without a visible error.");
  process.exit(1);
}

let pass = 0, fail = 0;
const check = (label, ok) => {
  if (ok) { pass++; console.log("ok  ", label); }
  else { fail++; console.log("FAIL", label); }
};

// A small network in the exact row record format payload_wire() sends:
// four people, two groups, one cut point, spanning two shape kinds.
const payload = {
  nodes: [
    { id: 1, label: "Ada",  x: 0.1, y: 0.1, degree: 2, between: 0.5,
      close: 0.8, eigen: 0.9, group: 1, is_cut: false },
    { id: 2, label: "Bez",  x: 0.9, y: 0.1, degree: 3, between: 0.9,
      close: 0.9, eigen: 1.0, group: 1, is_cut: true },
    { id: 3, label: "Cato", x: 0.9, y: 0.9, degree: 2, between: 0.0,
      close: 0.6, eigen: 0.4, group: 2, is_cut: false },
    { id: 4, label: "Didi", x: 0.1, y: 0.9, degree: 1, between: 0.0,
      close: 0.5, eigen: 0.2, group: 2, is_cut: false }
  ],
  edges: [
    { from: 1, to: 2, weight: 2 },
    { from: 2, to: 3, weight: 1 },
    { from: 3, to: 4, weight: 3 },
    { from: 1, to: 3, weight: 1 }
  ],
  meta: { n: 4, m: 4, n_groups: 2 }
};

handlers["graph-data"](payload);

const svg = window.document.getElementById("network-map");
check("the map svg exists after data arrives", !!svg);
check("all four people render", svg.querySelectorAll(".node").length === 4);
check("all four ties render as curved paths",
  svg.querySelectorAll("g:first-child path").length === 4);

// Shapes are drawn around their own center and the person's group is
// moved to where they sit, so a group 2 square's corners lie within a
// node's width of the origin, and its group sits where its person is.
const square = svg.querySelector(".node.group-2 .mark");
const d = square.getAttribute("d");
const firstX = parseFloat(d.slice(1).split(",")[0]);
const placed = square.parentNode.getAttribute("transform");
const placedX = parseFloat(placed.slice("translate(".length));
check("square shape is placed at its center, not the corner",
  Math.abs(firstX) < 40 && placedX > 700);
check("the cut point carries its warning ring",
  !!svg.querySelector(".node.cut .cut-ring"));
check("nodes are keyboard stops with spoken labels",
  svg.querySelectorAll('.node[tabindex="0"][aria-label]').length === 4);

// Column form healing: the same data sent column by column still renders.
handlers["graph-data"]({
  nodes: {
    id: [1, 2], label: ["A", "B"], x: [0.2, 0.8], y: [0.5, 0.5],
    degree: [1, 1], between: [0, 0], close: [1, 1], eigen: [1, 1],
    group: [1, 1], is_cut: [false, false]
  },
  edges: { from: [1], to: [2], weight: [1] },
  meta: { n: 2, m: 1, n_groups: 1 }
});
check("column form data heals into a rendered map",
  window.document.querySelectorAll("#network-map .node").length === 2);

// Interaction: reload the full payload, then select and verify the
// spotlight dims exactly the out of reach person at depth one.
handlers["graph-data"](payload);
handlers["select-node"](1);
const dimmed = [...window.document.querySelectorAll(".node.dim")]
  .map((el) => el.getAttribute("data-id"));
check("depth one spotlight dims only the person two steps out",
  dimmed.length === 1 && dimmed[0] === "4");
check("the server hears about the selection", inputs.selected_node === 1);

handlers["reach-depth"](2);
check("depth two brings everyone into reach",
  window.document.querySelectorAll(".node.dim").length === 0);

handlers["focus-group"](2);
const litIds = [...window.document.querySelectorAll(".node:not(.dim)")]
  .map((el) => el.getAttribute("data-id")).sort();
check("group focus lights exactly that group",
  litIds.join(",") === "3,4");

handlers["label-mode"]("none");
handlers["clear-selection"]();
check("label mode none hides every label",
  window.document.querySelectorAll(".node-label.hide").length === 4);

// The view fits the network with a margin, so the fitted viewBox is
// larger than the node spread but not the whole world square.
handlers["graph-data"](payload);
const vb = window.document.getElementById("network-map")
  .getAttribute("viewBox").split(" ").map(Number);
check("the fitted view is a bounded square, not the raw world",
  vb[2] > 100 && vb[2] < 2200 && vb[2] === vb[3]);

// Dragging a node moves it and redraws its ties. Simulate a pointer
// press, a move past the threshold, and a release, then confirm the
// node center and an incident edge endpoint both moved.
const map = window.document.getElementById("network-map");
const nodeEl = map.querySelector('.node[data-id="1"]');
// A person's position is the transform on their group, which is the one
// attribute that changes when they move.
const placeOf = (el) => el.getAttribute("transform");
const beforeLabel = placeOf(nodeEl);
function pointer(type, x, y) {
  const ev = new window.Event(type, { bubbles: true });
  ev.clientX = x; ev.clientY = y; ev.pointerId = 1;
  nodeEl.dispatchEvent(ev);
}
nodeEl.setPointerCapture = () => {};
nodeEl.releasePointerCapture = () => {};
map.getBoundingClientRect = () => ({ left: 0, top: 0, width: 500, height: 500 });
const incident = map.querySelector('path[data-from="1"], path[data-to="1"]');
const edgeBefore = incident.getAttribute("d");
pointer("pointerdown", 50, 50);
pointer("pointermove", 200, 200);
pointer("pointerup", 200, 200);
const afterLabel = placeOf(nodeEl);
check("dragging a node moves it", beforeLabel !== afterLabel);
check("an incident tie follows the dragged node",
  edgeBefore !== incident.getAttribute("d"));

// A press with no movement is still a click that selects.
pointer("pointerdown", 60, 60);
pointer("pointerup", 61, 61);
check("a press without movement still selects the person",
  inputs.selected_node === 1);

// A new layout moves people in place. The drawing is not rebuilt, so
// the same elements are still on screen, the selection survives, and a
// tie follows its people to their new places.
handlers["graph-data"](payload);
handlers["select-node"](2);
const layoutMap = window.document.getElementById("network-map");
const adaEl = layoutMap.querySelector('.node[data-id="1"]');
const adaLabelBefore = placeOf(adaEl);
const adaTie = layoutMap.querySelector('path[data-from="1"]');
const adaTieBefore = adaTie.getAttribute("d");
handlers["layout-positions"]({ x: [0.9, 0.1, 0.1, 0.9], y: [0.9, 0.9, 0.1, 0.1] });
check("a new layout moves people without rebuilding the map",
  window.document.getElementById("network-map") === layoutMap &&
  layoutMap.querySelector('.node[data-id="1"]') === adaEl &&
  placeOf(adaEl) !== adaLabelBefore);
check("ties follow their people to the new layout",
  adaTie.getAttribute("d") !== adaTieBefore);
check("the selection survives a change of layout",
  inputs.selected_node === 2 &&
  layoutMap.querySelector('.node[data-id="2"]').classList.contains("chosen"));
const adaLabelAfter = placeOf(adaEl);
handlers["layout-positions"]({ x: [0.5, 0.5], y: [0.5, 0.5] });
check("positions for a different number of people are ignored",
  placeOf(adaEl) === adaLabelAfter);
handlers["clear-selection"]();

// Switching layout happens in the browser. Every layout the server has
// finished travels with the graph, so a change of the menu, or a press
// of the button, moves everyone at once with no message to the server.
// The button skips the recommendation under its own name, since that
// would move nobody, and wraps back to Recommended at the end.
const menuHost = window.document.createElement("div");
menuHost.innerHTML = '<select id="layout_choice">' +
  '<option value="auto">Recommended: Force</option>' +
  '<option value="force">Force, groups together</option>' +
  '<option value="stress">Stress, true distances</option>' +
  '<option value="kk">Kamada Kawai</option></select>';
window.document.body.appendChild(menuHost);
const withLayouts = JSON.parse(JSON.stringify(payload));
withLayouts.layouts = {
  force: { x: [0.1, 0.9, 0.9, 0.1], y: [0.1, 0.1, 0.9, 0.9] },
  stress: { x: [0.5, 0.9, 0.5, 0.1], y: [0.1, 0.5, 0.9, 0.5] },
  kk: { x: [0.2, 0.8, 0.8, 0.2], y: [0.5, 0.5, 0.6, 0.6] }
};
// The earlier layout test moved the shared sample in place, so the
// starting positions are set to the recommended layout's here, which is
// what the server sends.
withLayouts.nodes.forEach((n, i) => {
  n.x = withLayouts.layouts.force.x[i];
  n.y = withLayouts.layouts.force.y[i];
});
withLayouts.meta.layouts = { recommended: "force", info: [
  { key: "force", label: "Force, groups together", about: "Pulls." },
  { key: "stress", label: "Stress, true distances", about: "Steps." },
  { key: "kk", label: "Kamada Kawai", about: "Springs." }] };
handlers["graph-data"](withLayouts);
const menu = window.document.getElementById("layout_choice");
const nodeX = (id) => window.document.querySelector(
  '#network-map .node[data-id="' + id + '"]').getAttribute("transform");
const sentBefore = Object.keys(inputs).length;
const adaStart = nodeX(1);
const nextButton = window.document.querySelector(".map-next-layout");
nextButton.click();
check("the next layout button skips the recommendation's second entry",
  menu.value === "stress");
check("the next layout moves everyone at once, in the browser",
  nodeX(1) !== adaStart && Object.keys(inputs).length === sentBefore);
const caption = window.document.querySelector(".map-layout-caption");
check("the map names the layout it changed to, for eyes and ears",
  !!caption && caption.textContent.startsWith("Stress, true distances") &&
  caption.getAttribute("aria-live") === "polite");
nextButton.click();
nextButton.click();
check("the button wraps back to the recommendation",
  menu.value === "auto" && nodeX(1) === adaStart &&
  caption.textContent.startsWith("Recommended: Force"));
menu.value = "kk";
menu.dispatchEvent(new window.Event("change", { bubbles: true }));
const adaAtKk = nodeX(1);
check("choosing from the menu moves everyone at once", adaAtKk !== adaStart);
// The server hears about a layout the browser already holds once the
// changes pause, so its reply cannot land in the middle of a glide.
check("the server is told after the move, not during it",
  inputs.layout_choice === undefined);
await new Promise((done) => setTimeout(done, 400));
check("the server is told once changes pause", inputs.layout_choice === "kk");
handlers["layout-cache"]({ layouts: { circle: { x: [0, 1, 1, 0], y: [0, 0, 1, 1] } } });
menu.innerHTML += '<option value="circle">Circle by group</option>';
menu.value = "circle";
menu.dispatchEvent(new window.Event("change", { bubbles: true }));
check("a layout that arrives later switches as fast as the rest",
  nodeX(1) !== adaAtKk);
handlers["layout-cache"]({ layouts: { rings: { x: [0, 1], y: [0, 1] } } });
menu.innerHTML += '<option value="rings">Rings</option>';
menu.value = "rings";
const adaAtCircle = nodeX(1);
menu.dispatchEvent(new window.Event("change", { bubbles: true }));
check("a layout for a different number of people is never used",
  nodeX(1) === adaAtCircle);
check("a layout the browser does not hold is asked of the server at once",
  inputs.layout_choice === "rings");
menuHost.remove();

// The glyph system: many groups stay visually distinct. Build a payload
// with thirty six groups and confirm no two share a shape, variant, and
// color triple, which is what keeps them apart on screen.
const manyNodes = [];
const manyEdges = [];
for (let i = 1; i <= 36; i++) {
  manyNodes.push({ id: i, label: "P" + i, x: (i % 6) / 6, y: Math.floor(i / 6) / 6,
    degree: 1, between: 0, close: 1, eigen: 1, group: i, is_cut: false });
  if (i > 1) manyEdges.push({ from: i - 1, to: i, weight: 1 });
}
handlers["graph-data"]({ nodes: manyNodes, edges: manyEdges,
  meta: { n: 36, m: 35, n_groups: 36 } });
const seen = new Set();
[...window.document.querySelectorAll("#network-map .node")].forEach((el) => {
  const cls = [...el.classList];
  const color = cls.find((c) => c.startsWith("color-"));
  const variant = cls.find((c) => c.startsWith("var-"));
  const mark = el.querySelector(".mark");
  const shape = mark.tagName === "circle" ? "circle" : mark.getAttribute("d");
  seen.add(color + "|" + variant + "|" + shape);
});
check("thirty six groups get thirty six distinct glyphs", seen.size === 36);
check("groups past twelve use fill variants, not repeats",
  window.document.querySelectorAll("#network-map .node.var-1").length === 12 &&
  window.document.querySelectorAll("#network-map .node.var-2").length === 12);
check("variant two draws a centered pip",
  window.document.querySelectorAll("#network-map .node.var-2 .pip").length === 12);

// Full screen: the toggle moves the map and reading panel into the
// overlay layout, and Escape restores the split view.
// The panels are nested the way the real app nests them, several
// containers deep, since that nesting is what the overlay has to reach
// through.
const shell = window.document.createElement("div");
shell.innerHTML =
  '<div class="tab-content"><div class="tab-pane">' +
  '<div class="control-row">' +
  '<button id="fs-toggle" type="button">Full screen</button></div>' +
  '<div class="main-grid"><div class="map-panel"></div>' +
  '<div class="reading-panel"></div></div></div></div>';
window.document.body.appendChild(shell);
window.document.dispatchEvent(new window.CustomEvent("tessera:map-rendered"));
const fsBtn = window.document.getElementById("fs-toggle");
check("the full screen control is present in the interface", !!fsBtn);

const mapPanel = window.document.querySelector(".map-panel");
const readPanel = window.document.querySelector(".reading-panel");
const gridBefore = mapPanel.parentElement;

fsBtn.dispatchEvent(new window.Event("click", { bubbles: true }));
check("full screen expands the map and floats the reading panel",
  mapPanel.classList.contains("fullscreen") &&
  readPanel.classList.contains("floating-reading"));
// The overlay must be a direct child of the body, or a transform on any
// ancestor would trap it inside the page layout instead of covering it.
const overlay = window.document.getElementById("fs-overlay");
check("an overlay is attached directly to the body",
  !!overlay && overlay.parentElement === window.document.body);
check("both panels move into the overlay",
  mapPanel.parentElement === overlay &&
  readPanel.parentElement === overlay);
// A native full screen element is the only thing the browser paints, so
// a control outside the overlay is invisible precisely when it is
// needed. Both must be descendants of the overlay itself.
const exitBtn = window.document.getElementById("fs-exit");
check("full screen offers a visible way out", !!exitBtn);
check("the exit control sits inside the overlay",
  !!exitBtn && !!exitBtn.closest("#fs-overlay"));
const seeBtnIn = window.document.getElementById("fs-transparent");
check("the see through control also sits inside the overlay",
  !!seeBtnIn && !!seeBtnIn.closest("#fs-overlay"));
check("the exit control names the keyboard route too",
  !!exitBtn && /escape/i.test(exitBtn.getAttribute("aria-label")));
check("the toggle reports its state for assistive technology",
  fsBtn.getAttribute("aria-pressed") === "true" &&
  fsBtn.textContent === "Exit full screen");
const seeBtn = window.document.getElementById("fs-transparent");
seeBtn.dispatchEvent(new window.Event("click", { bubbles: true }));
check("the floating panel can be made see through",
  window.document.querySelector(".reading-panel").classList.contains("see-through"));
// The exit button leaves full screen, then it is restored for the
// keyboard check that follows.
window.document.getElementById("fs-exit")
  .dispatchEvent(new window.Event("click", { bubbles: true }));
check("the exit control leaves full screen",
  !mapPanel.classList.contains("fullscreen") &&
  !window.document.getElementById("fs-overlay"));

fsBtn.dispatchEvent(new window.Event("click", { bubbles: true }));
const esc = new window.Event("keydown", { bubbles: true });
esc.key = "Escape";
window.document.dispatchEvent(esc);
check("Escape leaves full screen",
  !mapPanel.classList.contains("fullscreen"));
check("the overlay is removed on leaving",
  !window.document.getElementById("fs-overlay"));
check("the panels return to where they came from",
  mapPanel.parentElement === gridBefore &&
  readPanel.parentElement === gridBefore);
check("the map still precedes the reading panel after returning",
  mapPanel.nextElementSibling === readPanel);

// Changing the data source away from a loaded network must wipe the
// map rather than leaving the previous one on screen.
handlers["graph-data"](payload);
check("a map is present before clearing",
  !!window.document.getElementById("network-map"));
handlers["clear-graph"]();
check("clearing removes the drawing",
  !window.document.getElementById("network-map"));
check("clearing leaves full screen behind",
  !window.document.querySelector(".map-panel.fullscreen"));

// When the overlay cannot cover the window, the control says so. The
// simulated browser reports a zero sized overlay, which is exactly the
// condition the check exists to catch.
window.requestAnimationFrame = (fn) => fn();
window.innerWidth = 1200;
window.innerHeight = 800;
const btn2 = window.document.getElementById("fs-toggle");
if (btn2) {
  btn2.dispatchEvent(new window.Event("click", { bubbles: true }));
  check("a full screen that does not cover the window reports itself",
    !!window.document.getElementById("fs-trouble"));
  btn2.dispatchEvent(new window.Event("click", { bubbles: true }));
  check("the report clears on leaving full screen",
    !window.document.getElementById("fs-trouble"));
}

// The whole client script must load without throwing. A handler that
// does not take exactly one argument aborts the file at that point, and
// everything defined below it, including entire modules, never runs.
const probe = new JSDOM('<body><div id="map-host"></div></body>',
  { pretendToBeVisual: true, runScripts: "outside-only" });
probe.window.matchMedia = () => ({ matches: true });
const probeHandlers = {}, probeInputs = {};
probe.window.Shiny = makeShinyStub(probeHandlers, probeInputs);
let loadError = null;
try {
  probe.window.eval(code);
  probe.window.document.dispatchEvent(
    new probe.window.Event("DOMContentLoaded"));
} catch (err) {
  loadError = err.message;
}
check("the client script loads without throwing", loadError === null);
check("every message handler takes exactly one argument",
  Object.values(probeHandlers).every((fn) => fn.length === 1));
check("the handlers defined after the first clear one still register",
  !!probeHandlers["clear-selection"] && !!probeHandlers["clear-graph"]);

// ---- Live layout ----------------------------------------------------
// The map arrives with computed coordinates and a control that hands it
// to the physics. What matters is that the control exists, that running
// it moves the drawing, and that the way back puts every person exactly
// where the server put them, since a reader who cannot undo an
// experiment will not run one.
handlers["graph-data"](payload);
const liveSvg = window.document.getElementById("network-map");
const liveButton = window.document.querySelector(".map-live");
check("the map offers a live layout control", !!liveButton);
check("the live layout control is offered for a small network",
  !!liveButton && !liveButton.disabled);

if (liveButton) {
  const placeOne = () => window.document
    .querySelector('.node[data-id="1"]').getAttribute("transform");
  const before = placeOne();
  // requestAnimationFrame runs straight through here, so one press is
  // one frame rather than an unbounded loop.
  let frames = 0;
  window.requestAnimationFrame = (fn) => {
    frames += 1;
    if (frames < 4) fn();
    return frames;
  };
  window.cancelAnimationFrame = () => {};
  liveButton.dispatchEvent(new window.Event("click", { bubbles: true }));
  check("starting the live layout moves the drawing",
    placeOne() !== before);
  check("the control reports that it is running",
    liveButton.getAttribute("aria-pressed") === "true");

  // Pinning. A reader double presses a person to nail them down, and
  // the map has to show which people are held.
  const nodeOne = window.document.querySelector('.node[data-id="1"]');
  nodeOne.dispatchEvent(new window.Event("dblclick", { bubbles: true }));
  check("a double press pins a person", nodeOne.classList.contains("held"));
  nodeOne.dispatchEvent(new window.Event("dblclick", { bubbles: true }));
  check("a second double press releases them",
    !nodeOne.classList.contains("held"));

  // And the keyboard reaches it, since a control only the mouse can
  // reach is not a control.
  nodeOne.dispatchEvent(new window.KeyboardEvent("keydown",
    { key: "p", bubbles: true }));
  check("the keyboard can pin a person too",
    nodeOne.classList.contains("held"));

  const spreadButton = window.document.querySelector(".map-spread");
  check("the map offers a spacing control", !!spreadButton);
  if (spreadButton) {
    const firstLabel = spreadButton.getAttribute("aria-label");
    spreadButton.dispatchEvent(new window.Event("click", { bubbles: true }));
    check("the spacing control names the setting it moved to",
      spreadButton.getAttribute("aria-label") !== firstLabel &&
      /Spacing:/.test(spreadButton.getAttribute("aria-label")));
  }

  const homeButton = window.document.querySelector(
    '[aria-label="Back to the computed layout"]');
  check("there is a way back to the computed layout", !!homeButton);
  if (homeButton) {
    homeButton.dispatchEvent(new window.Event("click", { bubbles: true }));
    check("the way back restores the layout the server sent",
      placeOne() === before);
    check("the control reports that it stopped",
      liveButton.getAttribute("aria-pressed") === "false");
    check("going back to the computed layout releases every pin",
      !window.document.querySelector(".node.held"));
  }
}

// ---- A click chooses a person, and they stay chosen ------------------
// A browser sends a click after every press and release. The press on
// a person already chose them, so the click must not go on to reach the
// map behind, where a click clears the choice: that chose and unchose
// the person in one moment, and the panel flicked to them and back.
{
  const fresh = JSON.parse(JSON.stringify(payload));
  handlers["graph-data"](fresh);
  const clickMap = window.document.getElementById("network-map");
  const bez = clickMap.querySelector('.node[data-id="2"]');
  bez.setPointerCapture = () => {};
  bez.releasePointerCapture = () => {};
  const send = (el, type) => {
    const ev = new window.Event(type, { bubbles: true });
    ev.clientX = 10; ev.clientY = 10; ev.pointerId = 1;
    el.dispatchEvent(ev);
  };
  send(bez, "pointerdown");
  send(bez, "pointerup");
  send(bez, "click");
  check("a click on a person leaves them chosen", inputs.selected_node === 2);
  send(clickMap, "click");
  check("a click on empty map clears the choice", inputs.selected_node === null);
}

// ---- Springs --------------------------------------------------------
// With springs on, dragging Ada pulls Bez and Cato, who are tied to
// her, and Didi, tied only to Cato, less. Let go, Ada stays where she was
// dropped and the others spring back to exactly where they were. Frames
// are queued and run by hand here, a few at a time, since the springs
// keep asking for frames for as long as anyone is held.
{
  // A page without an address has no storage in jsdom, so a small
  // stand in takes its place. The app reads and writes it inside a try,
  // so it copes without one, but the choice has to be stored to test it.
  if (!window.localStorage) {
    const store = {};
    Object.defineProperty(window, "localStorage", { value: {
      getItem: (k) => (k in store ? store[k] : null),
      setItem: (k, v) => { store[k] = String(v); },
      removeItem: (k) => { delete store[k]; }
    } });
  }
  window.localStorage.setItem("tessera-springs", "on");
  const queued = [];
  window.requestAnimationFrame = (fn) => { queued.push(fn); return queued.length; };
  window.cancelAnimationFrame = () => {};
  const runFrames = (count) => {
    for (let k = 0; k < count && queued.length > 0; k += 1) queued.shift()();
  };
  const fresh = JSON.parse(JSON.stringify(payload));
  handlers["graph-data"](fresh);
  const springMap = window.document.getElementById("network-map");
  springMap.getBoundingClientRect = () => ({ left: 0, top: 0, width: 500, height: 500 });
  const at = (id) => springMap.querySelector('.node[data-id="' + id + '"]').getAttribute("transform");
  const start = { 1: at(1), 2: at(2), 3: at(3), 4: at(4) };
  const ada = springMap.querySelector('.node[data-id="1"]');
  ada.setPointerCapture = () => {};
  ada.releasePointerCapture = () => {};
  const press = (type, x, y) => {
    const ev = new window.Event(type, { bubbles: true });
    ev.clientX = x; ev.clientY = y; ev.pointerId = 1;
    ada.dispatchEvent(ev);
  };
  press("pointerdown", 60, 60);
  press("pointermove", 120, 160);
  runFrames(30);
  check("with springs on, the people tied to a dragged person follow",
    at(2) !== start[2] && at(3) !== start[3]);
  // Didi is tied to Cato, not to Ada, so the pull reaches her through
  // Cato and is weaker by the time it does.
  const shift = (id) => {
    const [x0, y0] = start[id].match(/[-\d.]+/g).map(Number);
    const [x1, y1] = at(id).match(/[-\d.]+/g).map(Number);
    return Math.hypot(x1 - x0, y1 - y0);
  };
  check("someone two ties away moves less than someone tied directly",
    shift(4) < shift(3));
  const dropped = at(1);
  press("pointerup", 120, 160);
  runFrames(600);
  check("let go, the dragged person stays where they were dropped",
    at(1) === dropped && at(1) !== start[1]);
  check("and everyone else settles back exactly where they were",
    at(2) === start[2] && at(3) === start[3] && at(4) === start[4]);
  check("once settled, no more frames are asked for", queued.length === 0);
  const toggle = window.document.querySelector(".map-springs");
  check("the map offers a springs control that says it is on",
    !!toggle && toggle.getAttribute("aria-pressed") === "true");
  toggle.click();
  check("the control turns springs off and says so",
    toggle.getAttribute("aria-pressed") === "false" &&
    window.localStorage.getItem("tessera-springs") === "off");
  const before2 = at(2);
  press("pointerdown", 120, 160);
  press("pointermove", 200, 240);
  press("pointerup", 200, 240);
  runFrames(30);
  check("with springs off, a drag moves only the person dragged", at(2) === before2);
  window.localStorage.removeItem("tessera-springs");
}

// ---- The table viewer -----------------------------------------------
// The open control, the search box, the sortable headings, and the file
// are all one script working on a copy of a table. The copy is what
// makes this testable without a server: a table in the markup is all it
// ever needs.
const tableDom = new JSDOM(
  '<body>' +
  '<div data-table-block data-table-title="People">' +
  '<button data-table-open="full" data-table-title="People">Open</button>' +
  '<table data-table-name="preview"><thead><tr><th>Name</th>' +
  '<th>Ties</th></tr></thead><tbody>' +
  '<tr><td>Ada</td><td>9</td></tr></tbody></table>' +
  '<table data-table-name="full"><thead><tr><th>Name</th><th>Ties</th>' +
  '</tr></thead><tbody>' +
  '<tr><td>Ada</td><td>9</td></tr>' +
  '<tr><td>Bess</td><td>11</td></tr>' +
  '<tr><td>Cyrus</td><td>2</td></tr>' +
  '</tbody></table></div></body>',
  { pretendToBeVisual: true, runScripts: "outside-only" });
tableDom.window.eval(readFileSync("www/tables.js", "utf8"));
const tw = tableDom.window;
const tdoc = tw.document;

tdoc.querySelector("[data-table-open]")
  .dispatchEvent(new tw.Event("click", { bubbles: true }));
const view = tdoc.querySelector(".table-view");
check("the open control raises a table view", !!view);
check("the control opens the named table, not the preview beside it",
  !!view && view.querySelectorAll("tbody tr").length === 3);
check("the table on the page is left as it was",
  tdoc.querySelector('table[data-table-name="full"] tbody').rows.length === 3);

if (view) {
  // Searching filters, and the count says what was left.
  const search = view.querySelector("input[type=search]");
  search.value = "Bess";
  search.dispatchEvent(new tw.Event("input", { bubbles: true }));
  check("searching narrows the rows",
    view.querySelectorAll("tbody tr").length === 1);
  check("the count says how many rows were left",
    view.querySelector(".table-view-count").textContent.indexOf("1 of 3") >= 0);
  search.value = "";
  search.dispatchEvent(new tw.Event("input", { bubbles: true }));

  // A column of numbers sorts as numbers. Sorting it as text would put
  // 11 above 9.
  const numberHead = view.querySelectorAll("thead th")[1];
  numberHead.dispatchEvent(new tw.Event("click", { bubbles: true }));
  const order = Array.from(view.querySelectorAll("tbody tr"))
    .map((row) => row.cells[1].textContent.trim());
  check("a numeric column sorts largest first, not as text",
    order.join(",") === "11,9,2");
  check("the sorted heading says which way it is sorting",
    numberHead.getAttribute("aria-sort") === "descending");

  // The file carries what is on screen, headings included.
  const csv = tw.TesseraTables.toCsv(
    view.querySelector("table"),
    Array.from(view.querySelectorAll("tbody tr")));
  check("the file carries the headings and the rows",
    csv.split("\n").length === 4 && csv.indexOf('"Name","Ties"') === 0);

  // Escape closes it and puts the page back the way it was.
  tdoc.dispatchEvent(new tw.KeyboardEvent("keydown",
    { key: "Escape", bubbles: true }));
  check("escape closes the table view",
    !tdoc.querySelector(".table-view"));
}

check("a column of numbers is recognized as numbers", (() => {
  const rows = Array.from(
    tdoc.querySelectorAll('table[data-table-name="full"] tbody tr'));
  return tw.TesseraTables.columnIsNumeric(rows, 1) &&
    !tw.TesseraTables.columnIsNumeric(rows, 0);
})());

// A share column carries a percent sign and is still a number, or a
// table of shares sorts with nine percent above ten.
check("a percent is read as a number",
  tw.TesseraTables.cellNumber({ textContent: "73.1%" }) === 73.1);

// ---- Opening a whole card ------------------------------------------
// A research card is held to one height with the rest of it behind the
// control in its heading. The copy the control opens has to swap the
// shortened table for the whole one, so a card showing four of sixteen
// arrangements opens showing sixteen and not four followed by sixteen.
const cardDom = new JSDOM(
  '<body>' +
  '<div class="research-card-inner" data-table-block ' +
  'data-table-title="Census">' +
  '<div class="card-clip-head"><h3>Census</h3>' +
  '<button data-panel-open="" data-table-title="Census">Open</button>' +
  '</div><div class="card-clip">' +
  '<h4>Dyads</h4>' +
  '<table><thead><tr><th>Pair</th><th>Count</th></tr></thead><tbody>' +
  '<tr><td>Mutual</td><td>35</td></tr>' +
  '<tr><td>Null</td><td>125</td></tr></tbody></table>' +
  '<h4>Triads</h4>' +
  '<div data-panel-drop>' +
  '<table><thead><tr><th>Code</th><th>Count</th></tr></thead><tbody>' +
  '<tr><td>003</td><td>365</td></tr></tbody></table></div>' +
  '<div class="table-hidden" aria-hidden="true">' +
  '<table data-table-name="full"><thead><tr><th>Code</th><th>Count</th>' +
  '</tr></thead><tbody>' +
  '<tr><td>003</td><td>365</td></tr>' +
  '<tr><td>012</td><td>100</td></tr>' +
  '<tr><td>102</td><td>336</td></tr></tbody></table></div>' +
  '</div></div></body>',
  { pretendToBeVisual: true, runScripts: "outside-only" });
cardDom.window.eval(readFileSync("www/tables.js", "utf8"));
const cw = cardDom.window;
const cdoc = cw.document;

cdoc.querySelector("[data-panel-open]")
  .dispatchEvent(new cw.Event("click", { bubbles: true }));
const panel = cdoc.querySelector(".table-view");
check("the card heading control opens the whole card", !!panel);

if (panel) {
  const tables = panel.querySelectorAll(".table-view-one table");
  check("the shortened table is dropped and the whole one kept",
    tables.length === 2);
  check("the triad table opens at its full length",
    tables.length === 2 && tables[1].tBodies[0].rows.length === 3);
  check("each table gets its own toolbar",
    panel.querySelectorAll(".table-view-bar").length === 2);
  check("each table gets its own counter",
    panel.querySelectorAll(".table-view-count").length === 2);

  // Searching one table must not touch the other.
  const searches = panel.querySelectorAll("input[type=search]");
  searches[0].value = "Mutual";
  searches[0].dispatchEvent(new cw.Event("input", { bubbles: true }));
  const firstRows = panel.querySelectorAll(".table-view-one")[0]
    .querySelectorAll("tbody tr").length;
  const secondRows = panel.querySelectorAll(".table-view-one")[1]
    .querySelectorAll("tbody tr").length;
  check("a search in one table leaves the other alone",
    firstRows === 1 && secondRows === 3);

  // The control that opened this has nothing to open from inside it.
  check("the opened copy carries no open control of its own",
    !panel.querySelector("[data-panel-open], [data-table-open]"));

  check("the card underneath is left as it was",
    cdoc.querySelectorAll(".card-clip table").length === 3 &&
    !!cdoc.querySelector(".card-clip .table-hidden"));

  cdoc.dispatchEvent(new cw.KeyboardEvent("keydown",
    { key: "Escape", bubbles: true }));
  check("escape closes the card panel", !cdoc.querySelector(".table-view"));
}

// ---- Names stay data ------------------------------------------------
// A person chip carries the name as an attribute and a listener reads
// it back. A name from an uploaded file therefore never sits inside a
// line of script, and characters that would end a quoted string arrive
// at the server exactly as they were typed.
const chipDom = new JSDOM(
  "<body><div class=\"chip-row\"></div></body>",
  { pretendToBeVisual: true, runScripts: "outside-only" });
const sent = {};
chipDom.window.Shiny = {
  setInputValue: (name, value) => { sent[name] = value; }
};
chipDom.window.eval(readFileSync("www/tables.js", "utf8"));
const awkward = "Ada O'Neil\\');alert(1)//";
const chipButton = chipDom.window.document.createElement("button");
chipButton.setAttribute("data-person", awkward);
chipButton.textContent = awkward;
chipDom.window.document.querySelector(".chip-row").appendChild(chipButton);
chipButton.dispatchEvent(new chipDom.window.Event("click", { bubbles: true }));
check("a person chip sends the name it carries",
  sent.chip_person === awkward);
check("the awkward characters survive unchanged",
  typeof sent.chip_person === "string" &&
  sent.chip_person.indexOf("alert(1)") > 0);

const modelButton = chipDom.window.document.createElement("button");
modelButton.setAttribute("data-model", "qwen2.5:7b");
chipDom.window.document.querySelector(".chip-row").appendChild(modelButton);
modelButton.dispatchEvent(new chipDom.window.Event("click", { bubbles: true }));
check("a model card sends the identifier it carries",
  sent.pull_choice === "qwen2.5:7b");

// A click that is not on a chip is left alone. Every disclosure in the
// app, on the Overview and in Help, opens through its default action, so
// canceling that default anywhere closes every one of them at once.
const plain = chipDom.window.document.createElement("details");
plain.innerHTML = "<summary>Where your data goes</summary><p>Here.</p>";
chipDom.window.document.body.appendChild(plain);
delete sent.chip_person;
const plainClick = new chipDom.window.MouseEvent("click",
  { bubbles: true, cancelable: true });
plain.querySelector("summary").dispatchEvent(plainClick);
check("a click on a summary keeps its default", !plainClick.defaultPrevented);
check("a click on a summary sends no person", !("chip_person" in sent));
const bodyClick = new chipDom.window.MouseEvent("click",
  { bubbles: true, cancelable: true });
chipDom.window.document.body.dispatchEvent(bodyClick);
check("a click on the page itself keeps its default",
  !bodyClick.defaultPrevented);

// ---- Show me walks through the parts it names -----------------------
// The walk is built from the list R sends, so the test sends a small one
// of its own, including a sentence with markup in it that must arrive
// as text.
const guideDom = new JSDOM(
  "<body><nav class=\"navbar\"><a data-value=\"Explore\">Explore</a>" +
  "<a data-value=\"Research\">Research</a></nav>" +
  "<a id=\"open_help\" href=\"#\">Help</a>" +
  "<select id=\"dataset\"></select><div id=\"layouts_body\"></div>" +
  "<button data-show-me=\"source nowhere layouts\">Show me</button></body>",
  { pretendToBeVisual: true, runScripts: "outside-only" });
const gw = guideDom.window;
gw.matchMedia = () => ({ matches: true });
gw.TESSERA_SHOW_ME = {
  source: { label: "Source", tab: "Explore", selector: "#dataset",
            text: "Pick <b>one</b>.", press: true },
  layouts: { label: "Map layouts", tab: "Research",
             selector: "#layouts_body", text: "Scores.", press: false }
};
// jsdom lays nothing out, so every element is given a size here.
gw.Element.prototype.getBoundingClientRect = function () {
  return { left: 10, top: 10, width: 100, height: 30, right: 110,
           bottom: 40, x: 10, y: 10 };
};
gw.Element.prototype.scrollIntoView = function () {};
const tabsPressed = [];
gw.document.querySelectorAll(".navbar a").forEach((link) =>
  link.addEventListener("click", () => tabsPressed.push(link.textContent)));
gw.eval(readFileSync("www/guide.js", "utf8"));
const settle = () => new Promise((done) => setTimeout(done, 60));
gw.document.querySelector("[data-show-me]")
  .dispatchEvent(new gw.MouseEvent("click", { bubbles: true }));
await settle();
const gdoc = gw.document;
check("Show me opens the walk", gw.tesseraShowMe.active());
check("a name the list does not have is dropped from the walk",
  gdoc.querySelector(".walk-count").textContent === "Step 1 of 2");
check("the first step names its part",
  gdoc.querySelector(".walk-title").textContent === "Source");
check("the card text arrives as text, never as markup",
  !gdoc.querySelector(".walk-text b") &&
  gdoc.querySelector(".walk-text").textContent === "Pick <b>one</b>.");
check("the step brings its tab forward", tabsPressed[0] === "Explore");
check("the oval carries five rings",
  gdoc.querySelectorAll(".walk-gyro svg").length === 5);
check("the first step offers no Back",
  gdoc.querySelector(".walk-back").style.visibility === "hidden");
gdoc.querySelector(".walk-next").click();
await settle();
check("Next moves to the following part on its own tab",
  gdoc.querySelector(".walk-title").textContent === "Map layouts" &&
  tabsPressed.includes("Research"));
check("the last step says Done",
  gdoc.querySelector(".walk-next").textContent === "Done");
gdoc.querySelector(".walk-back").click();
await settle();
check("Back returns to the part before",
  gdoc.querySelector(".walk-title").textContent === "Source");
gdoc.dispatchEvent(new gw.KeyboardEvent("keydown", { key: "Escape" }));
check("Escape ends the walk and removes the layer",
  !gw.tesseraShowMe.active() && !gdoc.querySelector(".beacon"));
check("focus returns to Help", gdoc.activeElement.id === "open_help");

// ---- A card says it is cut off only when it is ----------------------
// The community card holds a menu, two numbers, and a sentence, and it
// never fills the height the row is held to. A control offering to open
// it would promise something that is not there.
const clipDom = new JSDOM(
  '<body>' +
  '<div class="research-card-inner" data-table-block data-table-title="Full">' +
  '<div class="card-clip-head"><h3>Full</h3>' +
  '<button class="card-clip-open" data-panel-open>Open</button></div>' +
  '<div class="card-clip" id="tall"></div></div>' +
  '<div class="research-card-inner" data-table-block data-table-title="Short">' +
  '<div class="card-clip-head"><h3>Short</h3>' +
  '<button class="card-clip-open" data-panel-open>Open</button></div>' +
  '<div class="card-clip" id="short"></div></div>' +
  "</body>",
  { pretendToBeVisual: true, runScripts: "outside-only" });
clipDom.window.eval(readFileSync("www/tables.js", "utf8"));

// jsdom lays nothing out, so the two measurements are supplied the way
// a browser would report them.
const setSize = (id, scrollHeight, clientHeight) => {
  const node = clipDom.window.document.getElementById(id);
  Object.defineProperty(node, "scrollHeight",
    { value: scrollHeight, configurable: true });
  Object.defineProperty(node, "clientHeight",
    { value: clientHeight, configurable: true });
};
setSize("tall", 900, 430);
setSize("short", 310, 430);
clipDom.window.TesseraTables.measureClips();

const blockOf = (id) =>
  clipDom.window.document.getElementById(id).parentNode;
check("a card with more in it than fits says so",
  blockOf("tall").classList.contains("is-clipped"));
check("a card that fits does not",
  !blockOf("short").classList.contains("is-clipped"));

// One pixel of sub pixel rounding is not more content.
setSize("short", 431, 430);
clipDom.window.TesseraTables.measureClips();
check("a pixel of rounding does not count as more content",
  !blockOf("short").classList.contains("is-clipped"));

console.log("\n" + pass + " passed, " + fail + " failed");
process.exit(fail > 0 ? 1 : 0);
