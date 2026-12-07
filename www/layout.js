/* layout.js
   A force layout that runs in the browser, so the map can be pushed
   around while it is being read.

   The server already computes a layout in three passes and sends
   coordinates, and that layout is better than anything a few hundred
   frames of physics will find, because it knows about the communities
   and it separates overlapping nodes at the end. This file is not a
   replacement for it. It is for the other thing a reader wants, which
   is to take hold of a node, pull it out of the knot it is sitting in,
   and watch what it is attached to follow.

   Why this rather than a library. The map is already rendered by hand
   here, in the app's own shapes and palettes, with keyboard access and
   a full screen mode built around it. A library that owns the drawing
   would have to be given all of that back, one setting at a time, in
   every one of the ten appearance states this app supports. What a
   library would actually have supplied is the physics, which is this
   file, and the physics is the part with a published algorithm.

   The algorithm is Barnes and Hut (1986). Repulsion between every pair
   of nodes is the expensive term: done directly it is one calculation
   per pair, so ten times the nodes is a hundred times the work, which
   is exactly the wall people hit with interactive network plots. Barnes
   and Hut group distant nodes into a quadtree cell and treat the cell
   as one body, which turns the same term into node count times the log
   of node count. The accuracy of the approximation is one number,
   theta, below.

   Nothing here touches the DOM. It takes an array of positions, moves
   them, and stops. The renderer decides what to do about that. */

(function (root, factory) {
  "use strict";
  var api = factory();
  /* The browser gets a global; Node gets an export, because the
     benchmark and the tests run without a browser. */
  if (typeof module === "object" && module.exports) module.exports = api;
  if (root) root.TesseraLayout = api;
}(typeof self !== "undefined" ? self : null, function () {
  "use strict";

  /* Barnes and Hut's opening angle. A cell is treated as one body when
     its width divided by its distance is under this. Zero is an exact
     calculation and infinitely slow; one is fast and visibly wrong.
     The usual value is 0.9, and the usual value is right here. */
  var THETA = 0.9;

  /* How much of its speed a node keeps between frames. Below about 0.6
     the map stops before it has arranged itself; above about 0.95 it
     oscillates and never settles. */
  var FRICTION = 0.86;

  /* When the largest movement in a frame falls under this many world
     units, the arrangement has stopped changing in any way a reader
     could see, and the simulation stops on its own. A simulation that
     runs forever is a fan that runs forever. */
  var REST = 0.4;

  /* Cooling.

     Friction alone does not settle a network. Every arrangement has
     forces still pulling on it at rest, since a spring wanting to be
     seventy units long and a repulsion wanting to be further apart
     never both get their way, so the leftover pull keeps shuffling
     nodes back and forth by a pixel forever. That shuffle is what a
     reader sees as jitter, and it never stops on its own because
     nothing about it is decaying.

     So the forces are scaled by a temperature that falls a little every
     frame. Early on the map arranges itself freely; later the same
     leftover pull moves nothing, and the whole thing comes to a stop
     and stays there. Taking hold of a node reheats it, because a drag
     is a new question and deserves a fresh answer.

     This is the same device simulated annealing uses, and the same one
     the alpha parameter does in d3-force. */
  var COOLING = 0.985;
  var REHEAT = 0.55;
  var COLD = 0.02;

  /* ---- The quadtree ------------------------------------------------ */

  function makeCell(x, y, size) {
    return {
      x: x, y: y, size: size,
      mass: 0, cx: 0, cy: 0,
      body: null,        /* the single node here, while there is one */
      children: null
    };
  }

  function quadrantOf(cell, node) {
    var half = cell.size / 2;
    return (node.x >= cell.x + half ? 1 : 0) +
           (node.y >= cell.y + half ? 2 : 0);
  }

  function subdivide(cell) {
    var half = cell.size / 2;
    cell.children = [
      makeCell(cell.x, cell.y, half),
      makeCell(cell.x + half, cell.y, half),
      makeCell(cell.x, cell.y + half, half),
      makeCell(cell.x + half, cell.y + half, half)
    ];
  }

  function insert(cell, node, depth) {
    /* Two nodes at the same coordinates would subdivide forever, so the
       recursion is capped and the deepest cell simply holds both. This
       happens more often than it sounds: an uploaded file with repeated
       ties can put two people on the same point. */
    if (depth > 24) {
      cell.mass += 1;
      cell.cx += node.x;
      cell.cy += node.y;
      return;
    }
    if (cell.mass === 0 && cell.children === null) {
      cell.body = node;
      cell.mass = 1;
      cell.cx = node.x;
      cell.cy = node.y;
      return;
    }
    if (cell.children === null) {
      var held = cell.body;
      cell.body = null;
      subdivide(cell);
      insert(cell.children[quadrantOf(cell, held)], held, depth + 1);
    }
    cell.mass += 1;
    cell.cx += node.x;
    cell.cy += node.y;
    insert(cell.children[quadrantOf(cell, node)], node, depth + 1);
  }

  function build(nodes) {
    var minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
    nodes.forEach(function (n) {
      if (n.x < minX) minX = n.x;
      if (n.y < minY) minY = n.y;
      if (n.x > maxX) maxX = n.x;
      if (n.y > maxY) maxY = n.y;
    });
    if (!isFinite(minX)) return null;
    var size = Math.max(maxX - minX, maxY - minY, 1) * 1.05;
    var root = makeCell(minX, minY, size);
    nodes.forEach(function (n) { insert(root, n, 0); });
    return root;
  }

  /* The repulsion one node feels from a whole cell. A cell far enough
     away is one body at its center of mass; a cell that is too close is
     opened and its children are asked instead. */
  function repel(cell, node, strength, out) {
    if (cell === null || cell.mass === 0) return;
    if (cell.body === node && cell.mass === 1) return;
    var cx = cell.body ? cell.body.x : cell.cx / cell.mass;
    var cy = cell.body ? cell.body.y : cell.cy / cell.mass;
    var dx = node.x - cx;
    var dy = node.y - cy;
    var distance2 = dx * dx + dy * dy;
    /* A floor on the distance keeps two nodes that land on the same
       point from being thrown to opposite ends of the world. */
    if (distance2 < 1e-4) {
      distance2 = 1e-4;
      dx = (Math.random() - 0.5) * 0.01;
      dy = (Math.random() - 0.5) * 0.01;
    }
    if (cell.children === null || (cell.size * cell.size) / distance2 <
        THETA * THETA) {
      var force = (strength * cell.mass) / distance2;
      out.x += dx * force;
      out.y += dy * force;
      return;
    }
    for (var i = 0; i < 4; i += 1) {
      repel(cell.children[i], node, strength, out);
    }
  }

  /* ---- The simulation ---------------------------------------------- */

  /* nodes: objects carrying x and y, which this mutates in place.
     edges: pairs of indices into that array.

     The tuning defaults are for a map in the app's world coordinates,
     which run zero to a thousand on a side. */
  function create(nodes, edges, options) {
    options = options || {};
    var repulsion = options.repulsion === undefined ? 2400 : options.repulsion;
    var springLength = options.springLength === undefined
      ? 70 : options.springLength;
    var springStrength = options.springStrength === undefined
      ? 0.035 : options.springStrength;
    var gravity = options.gravity === undefined ? 0.012 : options.gravity;
    var friction = options.friction === undefined ? FRICTION : options.friction;
    var rest = options.rest === undefined ? REST : options.rest;

    nodes.forEach(function (n) {
      if (typeof n.vx !== "number") n.vx = 0;
      if (typeof n.vy !== "number") n.vy = 0;
    });

    var centerX = 0, centerY = 0;
    nodes.forEach(function (n) { centerX += n.x; centerY += n.y; });
    if (nodes.length > 0) {
      centerX /= nodes.length;
      centerY /= nodes.length;
    }

    var api = {
      nodes: nodes,
      edges: edges,
      /* A pinned node is held where it is and pulls its neighbors
         toward it. Dragging pins for the length of the drag, and a
         reader can pin one for good. */
      pinned: {},
      atRest: false,
      heat: 1,

      pin: function (index) { api.pinned[index] = true; },
      unpin: function (index) { delete api.pinned[index]; },
      unpinAll: function () { api.pinned = {}; },

      /* Warms the map back up. Anything that changes the question the
         arrangement is answering calls this: a drag, a node pinned or
         released, a change to how far apart things should sit. */
      reheat: function (amount) {
        api.heat = Math.max(api.heat, amount === undefined ? REHEAT : amount);
        api.atRest = false;
      },

      /* How far apart the arrangement should hold people. Reheats,
         because the answer it was settling on is no longer the one
         being asked for. */
      setSpread: function (value) {
        repulsion = value;
        springLength = 40 + value / 60;
        api.reheat(0.8);
      },

      /* One frame. Returns the largest distance any node moved, so the
         caller can decide to stop. */
      step: function () {
        if (api.heat < COLD) {
          api.atRest = true;
          return 0;
        }
        var tree = build(nodes);
        var force = { x: 0, y: 0 };
        var i, n;

        for (i = 0; i < nodes.length; i += 1) {
          n = nodes[i];
          force.x = 0;
          force.y = 0;
          repel(tree, n, repulsion, force);
          /* A pull toward the middle, so a piece with no ties to the
             rest does not drift off the map forever. */
          force.x += (centerX - n.x) * gravity;
          force.y += (centerY - n.y) * gravity;
          n.fx = force.x;
          n.fy = force.y;
        }

        for (i = 0; i < edges.length; i += 1) {
          var a = nodes[edges[i][0]];
          var b = nodes[edges[i][1]];
          if (!a || !b) continue;
          var dx = b.x - a.x;
          var dy = b.y - a.y;
          var distance = Math.sqrt(dx * dx + dy * dy) || 0.001;
          var pull = (distance - springLength) * springStrength;
          var ux = (dx / distance) * pull;
          var uy = (dy / distance) * pull;
          a.fx += ux;
          a.fy += uy;
          b.fx -= ux;
          b.fy -= uy;
        }

        var largest = 0;
        for (i = 0; i < nodes.length; i += 1) {
          n = nodes[i];
          if (api.pinned[i]) {
            n.vx = 0;
            n.vy = 0;
            continue;
          }
          n.vx = (n.vx + n.fx * api.heat) * friction;
          n.vy = (n.vy + n.fy * api.heat) * friction;
          /* A speed limit. Without it a node that starts on top of
             another is thrown across the map in one frame and the whole
             arrangement has to recover from it. */
          var speed = Math.sqrt(n.vx * n.vx + n.vy * n.vy);
          if (speed > 30) {
            n.vx = (n.vx / speed) * 30;
            n.vy = (n.vy / speed) * 30;
            speed = 30;
          }
          n.x += n.vx;
          n.y += n.vy;
          if (speed > largest) largest = speed;
        }
        api.heat *= COOLING;
        /* Rest means cold, and only cold.
           A quiet frame is not evidence of rest by itself. Velocity
           crosses near zero on every half cycle of a lightly damped
           oscillation, so a single frame under the speed floor can be
           a still-warm arrangement caught mid-swing rather than one
           that has actually stopped: the very next frame's forces,
           still scaled by a heat that has not run out, pick the motion
           back up. Measured directly on this simulation, a network
           whose speed dipped under the floor kept moving for tens of
           further units over the next several hundred frames, well
           after the moment it was declared settled.
           Cooling has no such failure mode. It falls by the same
           fraction every frame regardless of what the physics is
           doing, so once it crosses the floor the forces it scales are
           negligible and stay negligible; nothing pulls the map back
           into motion afterward. That is the one signal here that
           means what it says. */
        api.atRest = api.heat < COLD;
        return largest;
      },

      /* Runs until the arrangement is cold or the frame budget runs
         out, and returns the number of frames it took.
         Stopping is driven by atRest alone, the same flag a caller
         reads afterward, on purpose: an independent early exit here
         (a separate check on this frame's speed, say) would let
         settle() report done at a moment atRest itself does not agree
         with, which is exactly how a caller can be told an arrangement
         is at rest and then watch it keep moving. One flag, asked once
         each frame, is the only way the answer settle() gives and the
         answer atRest gives are the same answer, always.
         Cooling reaches the floor in the same number of frames every
         time regardless of the network, since it does not depend on
         the physics at all, so most networks finish well inside the
         default budget rather than exhausting it. */
      settle: function (maxFrames) {
        var limit = maxFrames || 400;
        var frames = 0;
        while (frames < limit && !api.atRest) {
          frames += 1;
          api.step();
        }
        return frames;
      }
    };
    return api;
  }

  /* What a network of this size costs per frame, in the terms that
     decide whether live layout is offered at all. Measured on the
     machine the app is running on rather than assumed, because the
     answer is different on a laptop and on a phone.

     The renderer calls this once and turns live layout off above the
     size where a frame stops fitting in a frame. */
  function measure(nodeCount, edgeCount, frames) {
    var nodes = [];
    var i;
    for (i = 0; i < nodeCount; i += 1) {
      nodes.push({ x: Math.random() * 1000, y: Math.random() * 1000 });
    }
    var edges = [];
    for (i = 0; i < edgeCount; i += 1) {
      edges.push([
        Math.floor(Math.random() * nodeCount),
        Math.floor(Math.random() * nodeCount)
      ]);
    }
    var sim = create(nodes, edges);
    var count = frames || 20;
    var started = Date.now();
    for (i = 0; i < count; i += 1) sim.step();
    return (Date.now() - started) / count;
  }

  /* Springs: the map as a jelly rather than a simulation.

     The live layout above answers the question "where should everyone
     be", from scratch, which is why it moves the whole map. A reader
     dragging one person is asking something smaller: what is attached
     to this, and how firmly. That deserves an answer that leaves the
     rest of the map alone, and it is the feel people know from
     visNetwork, where the people tied to a dragged node follow it on
     springs and wobble back into place when it is let go.

     Two springs on each person, and nothing else. Every tie is a spring
     whose resting length is the distance between its two people's own
     places, and every person is tied by a softer spring to their own
     place. When no one is being held, everyone is at their place and
     every spring is at its resting length, so nothing moves and nothing
     drifts: the arrangement the reader chose is exactly the one that is
     at rest. Pull one person and the springs on their ties pull their
     neighbors, more weakly their neighbors' neighbors, and so on, each
     step held back by that person's own spring home, so the movement
     dies away within a few steps instead of reaching the whole map.

     Let go, and the person stays where they were dropped: that spot
     becomes their place, and the resting length of each of their ties
     becomes the distance to their neighbors' places. The neighbors, now
     pulled out of their places, spring back, overshooting a little and
     settling, which is the wobble.

     Why it stays fast at any size. visNetwork runs its forces over
     every node on every frame, which is why it grinds to a halt on a
     large network. Here only people who are moving are worked on. A
     person joins in when a tie or a collision first pulls on them, and
     drops out once they are back in their place and still. A drag
     touches tens of people, not thousands, so its cost depends on how
     far the pull reaches rather than on how big the network is, and the
     renderer is told exactly who moved, so it redraws them and their
     ties and nothing else.

     Heavier people move less. Each person's mass grows with their
     number of ties, so a hub barely shifts when one of its many
     neighbors is pulled, as a hub with many anchors would. It also
     keeps the arithmetic stable: without it a person with hundreds of
     ties would take hundreds of springs' worth of force in one frame
     and fly off. People are also kept from passing through each other,
     by a short push between any two closer than `gap`.

     The constants were set by watching a chain, a star, and random
     networks of up to five thousand people: a pull is felt about three
     steps out, a release overshoots once and settles in about a second,
     and nothing oscillates for longer than that. */
  var SPRING_TIE = 0.05;
  var SPRING_HOME = 0.02;
  var SPRING_DAMP = 0.84;
  var SPRING_PUSH = 0.25;
  var SPRING_MASS_PER_TIE = 0.35;
  var SPRING_STILL = 0.06;
  var SPRING_CLOSE = 1.0;
  var SPRING_WAKE = 1.0;

  function springs(points, edges, options) {
    options = options || {};
    var n = points.length;
    var gap = options.gap === undefined ? 26 : options.gap;
    var x = new Float64Array(n), y = new Float64Array(n);
    var vx = new Float64Array(n), vy = new Float64Array(n);
    var hx = new Float64Array(n), hy = new Float64Array(n);
    var mass = new Float64Array(n);
    var active = new Uint8Array(n);
    var fixed = new Uint8Array(n);
    var i, k;
    for (i = 0; i < n; i += 1) {
      x[i] = hx[i] = points[i].x;
      y[i] = hy[i] = points[i].y;
    }

    /* Each person's neighbors in one flat list with a start offset per
       person, so walking someone's ties is a slice of an array rather
       than a search. A tie listed twice, or tying someone to themselves,
       is ignored. */
    var degree = new Int32Array(n);
    var seen = {};
    var pairs = [];
    edges.forEach(function (e) {
      var a = e[0], b = e[1];
      if (a === b || a < 0 || b < 0 || a >= n || b >= n) return;
      var key = a < b ? a + ":" + b : b + ":" + a;
      if (seen[key]) return;
      seen[key] = true;
      pairs.push(a, b);
      degree[a] += 1;
      degree[b] += 1;
    });
    var start = new Int32Array(n + 1);
    for (i = 0; i < n; i += 1) start[i + 1] = start[i] + degree[i];
    var fill = start.slice(0, n);
    var neighbor = new Int32Array(start[n]);
    for (k = 0; k < pairs.length; k += 2) {
      neighbor[fill[pairs[k]]++] = pairs[k + 1];
      neighbor[fill[pairs[k + 1]]++] = pairs[k];
    }
    for (i = 0; i < n; i += 1) mass[i] = 1 + SPRING_MASS_PER_TIE * degree[i];

    var list = [];      /* people currently moving */
    var held = -1;      /* the person in the reader's hand, if any */

    function wake(j) {
      if (active[j] || fixed[j] || j === held) return;
      active[j] = 1;
      vx[j] = vx[j] || 0;
      vy[j] = vy[j] || 0;
      list.push(j);
    }

    /* A grid one gap wide, holding everyone, so the people near a moving
       person can be found without looking at everyone. Rebuilt on each
       frame that has movement, which costs one pass over the people and
       is far less than the redraw it saves. */
    var grid = null;
    function buildGrid() {
      grid = {};
      for (var j = 0; j < n; j += 1) {
        var key = Math.floor(x[j] / gap) + "," + Math.floor(y[j] / gap);
        (grid[key] || (grid[key] = [])).push(j);
      }
    }
    function nearby(j, visit) {
      var cx = Math.floor(x[j] / gap), cy = Math.floor(y[j] / gap);
      for (var ox = -1; ox <= 1; ox += 1) {
        for (var oy = -1; oy <= 1; oy += 1) {
          var cell = grid[(cx + ox) + "," + (cy + oy)];
          if (!cell) continue;
          for (var t = 0; t < cell.length; t += 1) {
            if (cell[t] !== j) visit(cell[t]);
          }
        }
      }
    }

    var fx = new Float64Array(n), fy = new Float64Array(n);

    var api = {
      x: x,
      y: y,
      atRest: true,

      /* Takes hold of a person. They follow the hand exactly until they
         are let go. */
      grab: function (j) {
        if (j < 0 || j >= n) return;
        held = j;
        if (active[j]) {
          active[j] = 0;
          list.splice(list.indexOf(j), 1);
        }
        vx[j] = vy[j] = 0;
      },

      move: function (j, px, py) {
        if (j !== held) return;
        x[j] = px;
        y[j] = py;
        api.atRest = false;
        for (var t = start[j]; t < start[j + 1]; t += 1) wake(neighbor[t]);
      },

      /* Lets go. Where the person was dropped becomes their place, so
         they stay there, and everyone their move pulled out of place
         springs back to their own. */
      release: function (j) {
        if (j !== held) return;
        held = -1;
        hx[j] = x[j];
        hy[j] = y[j];
        for (var t = start[j]; t < start[j + 1]; t += 1) wake(neighbor[t]);
        api.atRest = list.length === 0;
      },

      /* A pinned person does not move at all, whatever pulls on them. */
      fix: function (j, on) {
        fixed[j] = on ? 1 : 0;
        if (on && active[j]) {
          active[j] = 0;
          list.splice(list.indexOf(j), 1);
        }
      },

      /* Moves everyone's place, for when the map has been given a new
         arrangement from outside, such as another layout. */
      rehome: function (xs, ys) {
        for (var j = 0; j < n; j += 1) {
          x[j] = hx[j] = xs[j];
          y[j] = hy[j] = ys[j];
          vx[j] = vy[j] = 0;
          active[j] = 0;
        }
        list = [];
        held = -1;
        api.atRest = true;
      },

      moving: function () { return list.length; },

      /* One frame. Returns the people who moved, so the renderer redraws
         them and their ties and nothing else. */
      step: function () {
        var moved = [];
        if (held >= 0) moved.push(held);
        if (list.length === 0) {
          api.atRest = held < 0;
          return moved;
        }
        buildGrid();
        var a, j, t, dx, dy, d, rest, f;
        for (a = 0; a < list.length; a += 1) {
          j = list[a];
          f = 0;
          /* The pull home. */
          fx[j] = (hx[j] - x[j]) * SPRING_HOME;
          fy[j] = (hy[j] - y[j]) * SPRING_HOME;
          /* Each tie, toward the length it has between the two people's
             own places. */
          for (t = start[j]; t < start[j + 1]; t += 1) {
            var o = neighbor[t];
            dx = x[o] - x[j];
            dy = y[o] - y[j];
            d = Math.sqrt(dx * dx + dy * dy) || 0.001;
            var hdx = hx[o] - hx[j], hdy = hy[o] - hy[j];
            rest = Math.sqrt(hdx * hdx + hdy * hdy);
            f = (d - rest) * SPRING_TIE;
            fx[j] += (dx / d) * f;
            fy[j] += (dy / d) * f;
          }
          /* Nobody passes through anybody. Two people are pushed apart
             only when they are closer than `gap` and closer than they
             sit in their own places, so a crowded arrangement, which a
             large network can have, is not rearranged just because it
             was touched; only being pressed together is resisted. */
          nearby(j, function (o) {
            var ddx = x[j] - x[o], ddy = y[j] - y[o];
            var dd = Math.sqrt(ddx * ddx + ddy * ddy);
            if (dd >= gap) return;
            var hox = hx[j] - hx[o], hoy = hy[j] - hy[o];
            var limit = Math.min(gap, Math.sqrt(hox * hox + hoy * hoy));
            if (dd >= limit) return;
            if (dd < 0.001) { ddx = 1; ddy = 0; dd = 1; }
            var push = (limit - dd) * SPRING_PUSH;
            fx[j] += (ddx / dd) * push;
            fy[j] += (ddy / dd) * push;
            wake(o);
          });
        }
        /* Only the people whose forces were worked out above move this
           frame. Anyone woken while moving them joins on the next one;
           moved now, with no force worked out, they would count as still
           and be sent back to sleep before they ever felt the pull. */
        var counted = list.length;
        var still = [];
        for (a = 0; a < counted; a += 1) {
          j = list[a];
          vx[j] = (vx[j] + fx[j] / mass[j]) * SPRING_DAMP;
          vy[j] = (vy[j] + fy[j] / mass[j]) * SPRING_DAMP;
          x[j] += vx[j];
          y[j] += vy[j];
          moved.push(j);
          var speed = Math.abs(vx[j]) + Math.abs(vy[j]);
          var away = Math.abs(x[j] - hx[j]) + Math.abs(y[j] - hy[j]);
          /* A pull strong enough to see wakes the people on the far end
             of each of this person's ties. */
          for (t = start[j]; t < start[j + 1]; t += 1) {
            var o2 = neighbor[t];
            if (active[o2]) continue;
            dx = x[o2] - x[j];
            dy = y[o2] - y[j];
            d = Math.sqrt(dx * dx + dy * dy);
            var hdx2 = hx[o2] - hx[j], hdy2 = hy[o2] - hy[j];
            if (Math.abs(d - Math.sqrt(hdx2 * hdx2 + hdy2 * hdy2)) > SPRING_WAKE) {
              wake(o2);
            }
          }
          /* Back in place and still: snapped exactly home and left out of
             the next frame. */
          if (speed < SPRING_STILL && away < SPRING_CLOSE) {
            var pulledOff = false;
            for (t = start[j]; t < start[j + 1]; t += 1) {
              if (neighbor[t] === held) { pulledOff = true; break; }
            }
            if (!pulledOff) still.push(j);
          }
        }
        if (still.length > 0) {
          for (a = 0; a < still.length; a += 1) {
            j = still[a];
            x[j] = hx[j];
            y[j] = hy[j];
            vx[j] = vy[j] = 0;
            active[j] = 0;
          }
          list = list.filter(function (p) { return active[p] === 1; });
        }
        api.atRest = list.length === 0 && held < 0;
        return moved;
      }
    };
    return api;
  }

  return { create: create, measure: measure, springs: springs, THETA: THETA };
}));
