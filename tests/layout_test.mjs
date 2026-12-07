// layout_test.mjs
/* The force layout, checked for correctness and then measured.
 *
 * The measurement is the point. Whether an interactive network plot
 * slows the app down is not a question to answer from memory of a
 * library. It is a number, it is different on every machine, and it is
 * cheap to take.
 *
 * Run with: node tests/layout_test.mjs
 */

import { createRequire } from "node:module";
import assert from "node:assert";

const require = createRequire(import.meta.url);
const Layout = require("../www/layout.js");

let pass = 0;
let fail = 0;
function check(label, run) {
  try {
    run();
    pass += 1;
    console.log("ok  ", label);
  } catch (error) {
    fail += 1;
    console.log("FAIL", label, "\n     ", error.message);
  }
}

/* A ring of nodes started on top of one another has one arrangement
   the forces can reach: a ring. This is the check that the springs and
   the repulsion are pulling against each other rather than one of them
   doing nothing. */
check("nodes that start on one point spread out", () => {
  const nodes = [];
  const edges = [];
  const n = 24;
  for (let i = 0; i < n; i += 1) {
    nodes.push({ x: 500 + Math.random() * 0.5, y: 500 + Math.random() * 0.5 });
    edges.push([i, (i + 1) % n]);
  }
  const sim = Layout.create(nodes, edges);
  sim.settle(600);
  let smallest = Infinity;
  for (let i = 0; i < n; i += 1) {
    for (let j = i + 1; j < n; j += 1) {
      const d = Math.hypot(nodes[i].x - nodes[j].x, nodes[i].y - nodes[j].y);
      if (d < smallest) smallest = d;
    }
  }
  assert.ok(smallest > 5, `closest pair is ${smallest.toFixed(2)} apart`);
  nodes.forEach((node) => {
    assert.ok(Number.isFinite(node.x) && Number.isFinite(node.y),
      "a coordinate went to infinity or to not a number");
  });
});

/* Two groups joined by one tie have to end up as two groups. If the
   repulsion were being applied to the wrong nodes, or the quadtree were
   returning the wrong cell, this is where it would show. */
check("two joined groups settle as two groups", () => {
  const nodes = [];
  const edges = [];
  for (let i = 0; i < 16; i += 1) {
    nodes.push({ x: 400 + Math.random() * 200, y: 400 + Math.random() * 200 });
  }
  for (let i = 0; i < 8; i += 1) {
    for (let j = i + 1; j < 8; j += 1) edges.push([i, j]);
  }
  for (let i = 8; i < 16; i += 1) {
    for (let j = i + 1; j < 16; j += 1) edges.push([i, j]);
  }
  edges.push([0, 8]);
  const sim = Layout.create(nodes, edges);
  sim.settle(800);

  const spread = (from, to) => {
    let sum = 0;
    let count = 0;
    for (let i = from; i < to; i += 1) {
      for (let j = i + 1; j < to; j += 1) {
        sum += Math.hypot(nodes[i].x - nodes[j].x, nodes[i].y - nodes[j].y);
        count += 1;
      }
    }
    return sum / count;
  };
  const middle = (from, to) => {
    let x = 0;
    let y = 0;
    for (let i = from; i < to; i += 1) {
      x += nodes[i].x;
      y += nodes[i].y;
    }
    return { x: x / (to - from), y: y / (to - from) };
  };
  const a = middle(0, 8);
  const b = middle(8, 16);
  const between = Math.hypot(a.x - b.x, a.y - b.y);
  const within = (spread(0, 8) + spread(8, 16)) / 2;
  assert.ok(between > within,
    `groups sit ${between.toFixed(1)} apart but are ${within.toFixed(1)} wide`);
});

/* A pinned node is what dragging uses. It has to stay exactly where it
   was put while everything around it moves. */
check("a pinned node does not move", () => {
  const nodes = [];
  const edges = [];
  for (let i = 0; i < 20; i += 1) {
    nodes.push({ x: Math.random() * 1000, y: Math.random() * 1000 });
    if (i > 0) edges.push([0, i]);
  }
  nodes[0].x = 123;
  nodes[0].y = 456;
  const sim = Layout.create(nodes, edges);
  sim.pin(0);
  sim.settle(200);
  assert.strictEqual(nodes[0].x, 123);
  assert.strictEqual(nodes[0].y, 456);
  const moved = nodes.slice(1).some((n) => Math.abs(n.x - 500) > 1);
  assert.ok(moved, "nothing around the pinned node moved at all");
});

/* An arrangement that has stopped changing says so, rather than being
   run forever by a caller with no way to tell. */
check("a settled simulation reports that it is at rest", () => {
  const nodes = [{ x: 0, y: 0 }, { x: 70, y: 0 }, { x: 35, y: 60 }];
  const edges = [[0, 1], [1, 2], [0, 2]];
  const sim = Layout.create(nodes, edges);
  const frames = sim.settle(2000);
  assert.ok(sim.atRest, `still moving after ${frames} frames`);
});

/* An empty network and a single node are both things an upload can be,
   and neither may throw. */
check("an empty network and a lone node are handled", () => {
  assert.doesNotThrow(() => Layout.create([], []).step());
  assert.doesNotThrow(() => Layout.create([{ x: 1, y: 1 }], []).settle(10));
});

/* ---- The measurement --------------------------------------------- */

/* Barnes and Hut turns the repulsion term from one calculation per
   pair into node count times the log of node count. Doubling the nodes
   should therefore cost a little over twice as much, not four times.
   Checking the shape rather than a fixed millisecond number keeps this
   from failing on a slower machine for no reason. */
check("cost grows close to linearly rather than quadratically", () => {
  const small = Layout.measure(500, 1500, 12);
  const large = Layout.measure(2000, 6000, 12);
  const growth = large / Math.max(small, 0.0001);
  /* Four times the nodes. Quadratic would be sixteen. */
  assert.ok(growth < 9,
    `four times the nodes cost ${growth.toFixed(1)} times as much`);
});

console.log("\nCost of one frame, on this machine:");
[
  [100, 300], [300, 900], [500, 1500], [1000, 3000],
  [2000, 6000], [5000, 15000]
].forEach(([n, m]) => {
  const ms = Layout.measure(n, m, 12);
  const budget = ms <= 16 ? "inside a frame"
    : ms <= 33 ? "half rate"
      : "too slow to run live";
  console.log(
    `  ${String(n).padStart(5)} people, ${String(m).padStart(6)} ties: ` +
    `${ms.toFixed(2)} ms per frame  (${budget})`);
});

/* The jitter check.
 *
 * Every arrangement has forces still pulling on it once it has settled:
 * a spring wanting to be seventy units long and a repulsion wanting to
 * be further apart never both get their way. Friction alone does not
 * stop that leftover pull, so nodes shuffle back and forth by a pixel
 * indefinitely, which is what a reader sees as jitter. The cooling has
 * to bring that to nothing and hold it there. */
check("the arrangement stops moving and stays stopped", () => {
  const nodes = [];
  const edges = [];
  for (let i = 0; i < 40; i += 1) {
    nodes.push({ x: Math.random() * 1000, y: Math.random() * 1000 });
  }
  for (let i = 0; i < 40; i += 1) {
    edges.push([i, (i + 1) % 40]);
    edges.push([i, (i + 7) % 40]);
  }
  const sim = Layout.create(nodes, edges);
  sim.settle(2000);
  assert.ok(sim.atRest, "never came to rest");

  // Two hundred more frames must move nothing a reader could see.
  const before = nodes.map((n) => ({ x: n.x, y: n.y }));
  for (let i = 0; i < 200; i += 1) sim.step();
  const moved = Math.max(...nodes.map((n, i) =>
    Math.hypot(n.x - before[i].x, n.y - before[i].y)));
  assert.ok(moved < 0.5,
    `still drifting ${moved.toFixed(3)} units after settling`);
});

/* And a settled map has to wake up when the reader touches it, or a
 * drag on a cold arrangement moves one node and nothing else. */
check("a settled arrangement wakes when it is disturbed", () => {
  const nodes = [];
  const edges = [];
  for (let i = 0; i < 20; i += 1) {
    nodes.push({ x: Math.random() * 400, y: Math.random() * 400 });
    if (i > 0) edges.push([i - 1, i]);
  }
  const sim = Layout.create(nodes, edges);
  sim.settle(2000);
  assert.ok(sim.atRest);

  nodes[0].x += 300;
  sim.reheat();
  assert.ok(!sim.atRest, "stayed cold after being disturbed");
  const before = nodes.slice(1).map((n) => ({ x: n.x, y: n.y }));
  for (let i = 0; i < 60; i += 1) sim.step();
  const moved = Math.max(...nodes.slice(1).map((n, i) =>
    Math.hypot(n.x - before[i].x, n.y - before[i].y)));
  assert.ok(moved > 1, "nothing followed the node that was moved");
});

/* Changing how far apart people should sit is a different question, so
 * it reheats too, and the arrangement has to actually spread out. */
check("asking for more room gives more room", () => {
  const build = () => {
    const nodes = [];
    const edges = [];
    for (let i = 0; i < 24; i += 1) {
      nodes.push({ x: 500 + Math.random() * 20, y: 500 + Math.random() * 20 });
      edges.push([i, (i + 1) % 24]);
    }
    return { nodes, edges };
  };
  const spanOf = (nodes) => {
    const xs = nodes.map((n) => n.x);
    const ys = nodes.map((n) => n.y);
    return Math.max(Math.max(...xs) - Math.min(...xs),
      Math.max(...ys) - Math.min(...ys));
  };
  const tight = build();
  const tightSim = Layout.create(tight.nodes, tight.edges);
  tightSim.setSpread(900);
  tightSim.settle(2000);

  const wide = build();
  const wideSim = Layout.create(wide.nodes, wide.edges);
  wideSim.setSpread(6000);
  wideSim.settle(2000);

  assert.ok(spanOf(wide.nodes) > spanOf(tight.nodes),
    `wide span ${spanOf(wide.nodes).toFixed(0)} is not above ` +
    `tight span ${spanOf(tight.nodes).toFixed(0)}`);
});

// Springs: dragging one person pulls the people tied to them, the pull
// fades with distance, and everything settles back. These pin the feel
// down in numbers, so a change to the constants that makes the map
// jittery, sluggish, or unstable shows up here.
const chain = () => ({
  points: Array.from({ length: 10 }, (_, k) => ({ x: 100 + 60 * k, y: 300 })),
  ties: Array.from({ length: 9 }, (_, k) => [k, k + 1])
});
const pull = (sim, i, toX, toY, frames) => {
  sim.grab(i);
  for (let f = 1; f <= frames; f += 1) {
    sim.move(i, toX, toY);
    sim.step();
  }
};
const settleAll = (sim) => {
  let frames = 0;
  while (!sim.atRest && frames < 3000) { sim.step(); frames += 1; }
  return frames;
};

// A chain is the clearest case: each person has one neighbor further
// out, so how far the pull carries can be read off person by person.
check("a pull reaches the people tied on, and fades step by step", () => {
  const { points, ties } = chain();
  const sim = Layout.springs(points, ties);
  pull(sim, 0, 100, 450, 80);
  const moved = [1, 2, 3, 6].map((k) => sim.y[k] - 300);
  assert.ok(moved[0] > 30, `the first neighbor moved only ${moved[0].toFixed(1)}`);
  assert.ok(moved[1] > 5 && moved[1] < moved[0], "the second moved less than the first");
  assert.ok(moved[2] < moved[1], "the third moved less than the second");
  assert.ok(Math.abs(moved[3]) < 0.5, "six ties away nothing moves");
});

// Exact equality is asked for on purpose. A person who ends a tenth of a
// unit off their place has drifted, and drift adds up drag after drag.
check("let go, the person stays and everyone else springs home", () => {
  const { points, ties } = chain();
  const sim = Layout.springs(points, ties);
  pull(sim, 0, 100, 450, 40);
  sim.release(0);
  const frames = settleAll(sim);
  assert.ok(sim.atRest, "the springs never came to rest");
  assert.ok(frames < 180, `settling took ${frames} frames, over three seconds`);
  assert.strictEqual(sim.y[0], 450);
  for (let k = 1; k < 10; k += 1) {
    assert.strictEqual(sim.y[k], 300, `person ${k} did not land home`);
  }
});

// No overshoot reads as dead and heavy; a large one reads as loose. Up to
// ten units past home, on a pull of one hundred fifty, is the range that
// reads as a spring.
check("a release overshoots a little, so it feels like a spring", () => {
  const { points, ties } = chain();
  const sim = Layout.springs(points, ties);
  pull(sim, 0, 100, 450, 40);
  sim.release(0);
  let lowest = Infinity;
  while (!sim.atRest) { sim.step(); lowest = Math.min(lowest, sim.y[1]); }
  assert.ok(lowest < 300 && lowest > 290,
    `the first neighbor swung to ${lowest.toFixed(1)}, not just past home`);
});

check("a pinned person does not move, whatever pulls on them", () => {
  const { points, ties } = chain();
  const sim = Layout.springs(points, ties);
  sim.fix(1, true);
  pull(sim, 0, 100, 450, 60);
  assert.strictEqual(sim.y[1], 300);
  assert.strictEqual(sim.y[2], 300);
});

// Four hundred people packed closer than the push distance, as a large
// network can be. Only being pressed together is resisted, so people far
// from the drag must not move at all.
check("touching a crowded map does not rearrange it", () => {
  const points = [];
  const ties = [];
  for (let k = 0; k < 400; k += 1) {
    points.push({ x: 500 + (k % 20) * 6, y: 500 + Math.floor(k / 20) * 6 });
    if (k > 0) ties.push([k - 1, k]);
  }
  const sim = Layout.springs(points, ties, { gap: 26 });
  sim.grab(399);
  sim.move(399, 1500, 1500);
  sim.step();
  sim.release(399);
  settleAll(sim);
  const shifted = points.slice(0, 380).filter((p, k) =>
    sim.x[k] !== p.x || sim.y[k] !== p.y).length;
  assert.strictEqual(shifted, 0, `${shifted} people far from the drag were moved`);
});

check("a hub with a thousand ties stays put and stable when shaken", () => {
  const points = [{ x: 0, y: 0 }];
  const ties = [];
  for (let k = 0; k < 1000; k += 1) {
    points.push({ x: 300 * Math.cos(k), y: 300 * Math.sin(k) });
    ties.push([0, k + 1]);
  }
  const sim = Layout.springs(points, ties);
  sim.grab(5);
  for (let f = 0; f < 12; f += 1) {
    sim.move(5, f % 2 ? 2000 : -2000, 0);
    sim.step();
  }
  sim.release(5);
  settleAll(sim);
  assert.ok(sim.atRest);
  for (let k = 0; k < 1001; k += 1) {
    assert.ok(Number.isFinite(sim.x[k]) && Number.isFinite(sim.y[k]));
  }
  assert.strictEqual(sim.x[0], 0);
});

// The test of the whole design: on five thousand people, a drag may wake
// a neighborhood but never the network. A fixed seed keeps the network
// the same on every run.
check("the cost of a drag follows the drag, not the size of the network", () => {
  let seed = 7;
  const random = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
  const n = 5000;
  const points = Array.from({ length: n }, () => ({ x: random() * 3000, y: random() * 3000 }));
  const ties = Array.from({ length: 15000 }, () =>
    [Math.floor(random() * n), Math.floor(random() * n)]);
  const sim = Layout.springs(points, ties);
  let most = 0;
  sim.grab(7);
  for (let f = 1; f <= 40; f += 1) {
    sim.move(7, points[7].x + 5 * f, points[7].y);
    most = Math.max(most, sim.step().length);
  }
  sim.release(7);
  while (!sim.atRest) most = Math.max(most, sim.step().length);
  assert.ok(most < n / 5, `${most} of ${n} people moved in one frame`);
});

console.log(`\n${pass} passed, ${fail} failed`);
if (fail > 0) process.exit(1);
