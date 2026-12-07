# layouts.R
# The arrangements the map can be drawn in, and how the app picks the
# one that reads best for a given network.
#
# Copyright Abhik Roy. Released under the PolyForm Noncommercial
# License 1.0.0. See LICENSE.md.
#
# No single layout suits every network. A force layout is a good
# general answer, but it draws a tree as a tangle of crossings that a
# tree layout would not have, it can stretch distances so two people a
# step apart look far apart, and on a dense network it produces the
# familiar ball of string where nothing can be read. So the map offers
# several, and the app recommends one.
#
# The recommendation has two parts. The shape of the network decides
# which layouts are worth trying at all: a tree layout only for a
# network with no loops or almost none, layers only for ties with a
# direction and no cycles, a circle only for a network small enough to
# read around its edge, and so on. Each layout that qualifies is then
# drawn and measured on four things the graph drawing literature uses
# to judge readability (Purchase 2002; Gansner, Koren, and North 2004):
#
#   Crossings. How many pairs of ties cross, per tie. Crossings are the
#   strongest single predictor of how hard a drawing is to read.
#   Distance fit. Normalized stress: how far the distances on the map
#   depart from the number of steps between people. A map where near
#   means close in the network is one a reader can trust by eye.
#   Group separation. The average silhouette of the groups found in the
#   ties, measured on the map, so groups the analysis found are groups
#   the eye can see.
#   Crowding. The share of people with someone else within a node's
#   width of them, which is where names and marks collide.
#
# Each measure is scaled across the layouts tried, from the best of them
# to the worst, and the four are combined with weights that put
# crossings first. The layout with the lowest combined score is the
# recommendation, and the sentence beside it says which measures won.
#
# The measures are computed on the coordinates the map will draw, after
# the overlap pass, so the comparison is between pictures a reader
# would actually see.

suppressPackageStartupMessages({
  library(igraph)
  library(tibble)
  library(dplyr)
})

# Every layout the map can offer, in menu order. The description is
# what a reader sees when choosing, so it says what the layout shows
# rather than how it is computed.
LAYOUTS <- tibble::tribble(
  ~key,       ~label,                      ~about,
  "force",    "Force, groups together",
    "People pull toward those they are tied to, and each group is drawn together.",
  "stress",   "Stress, true distances",
    "Distances on the map follow the number of steps between people.",
  "kk",       "Kamada Kawai",
    "A spring layout that also follows steps between people, common in older software.",
  "groups",   "Groups apart",
    "Ties inside a group pull harder than ties between groups, so groups sit apart.",
  "rings",    "Rings by connections",
    "The most connected people sit in the middle and the least connected on the edge.",
  "circle",   "Circle by group",
    "Everyone around one circle, group by group, so ties across the middle stand out.",
  "backbone", "Backbone",
    "Laid out on the strongest structural ties, which opens up a dense tangle.",
  "tree",     "Tree",
    "Branches out from the most central person, for a network with few or no loops.",
  "layers",   "Layers by direction",
    "Ties run one way, from top to bottom, for directed ties with no cycles."
)

# Past this many people the layouts are not all drawn and compared when
# the network loads. Measured on growing networks, the comparison added
# about four tenths of a second at 150 people, seven at 300, a second
# and a half at 400, and two at 500, and that time is spent before the
# map first appears. Above the limit the shape of the network still
# decides where it can, and the force layout, which the map used before
# there was a choice, is used otherwise.
LAYOUT_COMPARE_LIMIT <- 300
# Past the automatic limit the comparison can still be asked for, up to
# this size, from the Research tab, where a reader has chosen to wait.
LAYOUT_COMPARE_MAX <- 1500

# How the four measures are weighted when they are combined.
LAYOUT_WEIGHTS <- c(crossings = 0.35, stress = 0.25, groups = 0.20, crowding = 0.20)

# The facts about a network that decide which layouts are worth trying.
layout_shape <- function(metrics) {
  gi <- as_plain_igraph(metrics$graph)
  n <- vcount(gi)
  m <- ecount(gi)
  pieces <- components(gi)$no
  gd <- metrics$digraph
  groups <- metrics$membership
  sizes <- table(groups)
  list(
    n = n, m = m, pieces = pieces,
    mean_degree = if (n > 0) 2 * m / n else 0,
    # A forest has exactly one tie fewer than people in each piece. A
    # few extra ties still leave a tree the clearest drawing, so up to
    # one in twenty is allowed before the network stops counting.
    extra_ties = m - (n - pieces),
    tree_like = n >= 3 && (m - (n - pieces)) <= max(1, floor(0.05 * n)),
    directed_acyclic = !is.null(gd) && igraph::is_dag(gd),
    real_groups = sum(sizes >= 2)
  )
}

# Which layouts qualify for a network of this shape.
layout_choices <- function(shape) {
  n <- shape$n
  ok <- c(
    force    = TRUE,
    stress   = n >= 3 && n <= 5000,
    # Kamada Kawai has no fast approximation, and past five hundred
    # people it took close to a second, so it is offered up to there.
    kk       = n >= 3 && n <= 500,
    groups   = shape$real_groups >= 2,
    rings    = n >= 8 && n <= 5000,
    circle   = n >= 4 && n <= 150,
    # The backbone needs the oaqc package, which graphlayouts suggests
    # but does not install, so it is offered only where it can run.
    backbone = n >= 40 && n <= 3000 && shape$mean_degree >= 4 &&
      shape$pieces == 1 && requireNamespace("oaqc", quietly = TRUE),
    tree     = isTRUE(shape$tree_like),
    layers   = isTRUE(shape$directed_acyclic) && n <= 1000
  )
  LAYOUTS$key[LAYOUTS$key %in% names(ok)[ok]]
}

# One root per piece of the network, the most central person in each,
# so a tree branches out from the person a reader would start from.
tree_roots <- function(gi) {
  comp <- components(gi)
  close <- harmonic_centrality(gi, weights = NA)
  vapply(seq_len(comp$no), function(k) {
    members <- which(comp$membership == k)
    members[which.max(close[members])]
  }, numeric(1))
}

# Stress majorization (Gansner, Koren, and North 2004) places people so
# that distances on the map match the number of steps between them as
# closely as possible. The full method compares every pair of people,
# which took seven seconds at two thousand people. Past six hundred,
# sparse stress (Ortmann, Klimenta, and Brandes 2016) is used instead:
# each person is placed against a fixed set of pivot people rather than
# against everyone, which keeps the picture and costs a fraction of a
# second. It handles only a network in one piece, so each piece is laid
# out on its own and the pieces are packed side by side.
STRESS_FULL_LIMIT <- 600
stress_layout <- function(gi) {
  if (vcount(gi) <= STRESS_FULL_LIMIT) {
    return(graphlayouts::layout_with_stress(gi, weights = NA))
  }
  pack_pieces(gi, function(piece) {
    k <- vcount(piece)
    if (k < 3) return(cbind(seq_len(k) - 1, 0))
    if (k <= STRESS_FULL_LIMIT) return(graphlayouts::layout_with_stress(piece, weights = NA))
    # A hundred and fifty rounds rather than the default five hundred.
    # The layout had settled by then on every network tried, and the
    # rounds past it cost three times as long for no visible change.
    graphlayouts::layout_with_sparse_stress(piece, pivots = min(50, k - 1),
                                            iter = 150)
  })
}

# Lays out each piece of a network with `fn` and packs the pieces into
# rows, largest first, each scaled so its area follows its size. This
# is shelf packing: simple, quick, and enough to keep pieces apart
# without wasting much of the map.
pack_pieces <- function(gi, fn) {
  comp <- components(gi)
  out <- matrix(0, vcount(gi), 2)
  order_pieces <- order(-comp$csize)
  row_width <- sqrt(sum(comp$csize)) * 2.2
  x0 <- 0; y0 <- 0; row_height <- 0
  for (k in order_pieces) {
    members <- which(comp$membership == k)
    xy <- as.matrix(fn(induced_subgraph(gi, members)))[, 1:2, drop = FALSE]
    xy <- sweep(xy, 2, apply(xy, 2, min))
    span <- max(apply(xy, 2, max), 1e-9)
    size <- sqrt(length(members)) * 1.6
    xy <- xy / span * size
    w <- max(xy[, 1]) + 1
    h <- max(xy[, 2]) + 1
    if (x0 > 0 && x0 + w > row_width) {
      x0 <- 0
      y0 <- y0 + row_height
      row_height <- 0
    }
    out[members, ] <- cbind(xy[, 1] + x0, xy[, 2] + y0)
    x0 <- x0 + w
    row_height <- max(row_height, h)
  }
  out
}

# Rings by connections. Everyone is put into at most four bands of
# connectedness, the most connected in the middle, each band a ring a
# reader can see; nine or ten rings of one degree each sit too close
# together for the eye to pick out.
#
# Placing people around their ring is the part that has to be quick.
# The usual method (Brandes and Pich's radial stress, as graphlayouts
# implements it) compares every pair of people and took seventeen
# seconds at two thousand. This one takes a fraction of a second at any
# size. A force layout, which already puts each person on the side of
# the network their ties pull them to, is drawn first, and each person
# keeps the direction they have from the network's center. They are
# moved onto their band's ring along that direction, and then the people
# on each ring are spaced evenly around it in the same order. Keeping
# the order keeps neighbors beside one another, so groups stay together
# in their own stretch of each ring; spacing them evenly means no two
# people on a ring can land on top of each other. The most connected
# band, when it holds more than one person, gets a small ring of its
# own rather than a single crowded point.
rings_layout <- function(gi, degree, groups) {
  n <- vcount(gi)
  cuts <- unique(stats::quantile(degree, c(0, 0.5, 0.8, 0.95, 1), type = 1))
  band <- if (length(cuts) > 1) {
    as.integer(cut(degree, cuts, include.lowest = TRUE))
  } else {
    rep(1L, n)
  }
  top <- max(band)
  base <- layout_with_fr(gi, weights = NA, grid = fr_grid(gi))
  center <- colMeans(base[band == top, , drop = FALSE])
  angle <- atan2(base[, 2] - center[2], base[, 1] - center[1])
  # Rings are evenly spaced, one step apart, with the outermost band
  # farthest out. The innermost band sits six tenths of a step out when
  # it holds more than one person, and at the center when it is one.
  radius <- (top - band) + ifelse(band == top & sum(band == top) > 1, 0.6, 0)
  for (b in unique(band)) {
    on_ring <- which(band == b)
    if (length(on_ring) < 2) next
    ordered <- on_ring[order(angle[on_ring])]
    # The first person keeps their direction, and the rest follow at
    # even steps, so the ring turns as little as possible from the
    # force layout it came from.
    start <- angle[ordered[1]]
    angle[ordered] <- start + 2 * pi * (seq_along(ordered) - 1) / length(ordered)
  }
  cbind(radius * cos(angle), radius * sin(angle))
}

# The raw coordinates of one layout, before the overlap pass, as a two
# column matrix in the network's own order. Every layout is seeded, so
# the same network always comes back as the same picture.
layout_raw <- function(metrics, key) {
  gi <- as_plain_igraph(metrics$graph)
  n <- vcount(gi)
  degree <- igraph::degree(gi)
  groups <- metrics$membership
  xy <- with_seed(42, switch(key,
    # The same call compute_layout() makes, with the same seed, so the
    # force layout drawn here and the one drawn there agree exactly.
    force = layout_with_fr(gi, weights = E(gi)$weight, grid = fr_grid(gi)),
    stress = stress_layout(gi),
    # igraph reads the weight attribute as a distance here, which would
    # put strong ties far apart, so strengths are left out.
    kk = layout_with_kk(gi, weights = NA),
    groups = {
      # Within a group a tie pulls eight times as hard as across groups.
      # Eight was the smallest factor that separated the groups in every
      # sample without collapsing each group into a point.
      el <- as_edgelist(gi, names = FALSE)
      inside <- groups[el[, 1]] == groups[el[, 2]]
      layout_with_fr(gi, weights = ifelse(inside, 8, 1), grid = fr_grid(gi))
    },
    rings = rings_layout(gi, degree, groups),
    circle = layout_in_circle(gi, order = order(groups, -degree)),
    backbone = graphlayouts::layout_as_backbone(gi, keep = 0.4)$xy,
    tree = {
      xy <- layout_as_tree(gi, root = tree_roots(gi))
      # igraph puts the root at the top of its own axes, which is the
      # bottom of a screen, so the tree is turned the right way up.
      cbind(xy[, 1], -xy[, 2])
    },
    layers = {
      gd <- metrics$digraph
      lay <- layout_with_sugiyama(gd)$layout
      lay <- lay[match(V(gi)$name, V(gd)$name), , drop = FALSE]
      cbind(lay[, 1], -lay[, 2])
    },
    stop("Unknown layout: ", key)
  ))
  xy <- as.matrix(xy)[, 1:2, drop = FALSE]
  if (nrow(xy) != n || any(!is.finite(xy))) stop("The layout did not place everyone.")
  xy
}

# Turns raw coordinates into what the map draws: the force layout's
# pull toward each group, the overlap pass when asked for, and the unit
# square. The raw coordinates are the expensive part and this is cheap,
# so the comparison and the map can share one set of raw coordinates
# and finish them differently.
finish_raw <- function(metrics, key, xy, separate = TRUE) {
  if (identical(key, "force")) {
    groups <- igraph::vertex_attr(metrics$graph, "group")
    return(finish_layout(xy[, 1], xy[, 2],
                         if (is.null(groups)) NULL else as.integer(groups),
                         pull = 0.20, separate = separate))
  }
  finish_layout(xy[, 1], xy[, 2], NULL, pull = 0, separate = separate)
}

# One layout ready for the map, made from nothing. The force layout is
# the one the map has always used, so it goes through the same function
# as before, which gives the same coordinates as finishing it here.
draw_layout <- function(metrics, key) {
  if (identical(key, "force")) return(compute_layout(metrics$graph))
  finish_raw(metrics, key, layout_raw(metrics, key))
}

# The same layout without the overlap pass, for the comparison.
sketch_layout <- function(metrics, key) {
  finish_raw(metrics, key, layout_raw(metrics, key), separate = FALSE)
}

# The raw coordinates of one layout for a library, computed once and
# kept, so measuring a layout and showing it never pay for it twice.
lib_raw <- function(lib, key) {
  if (is.null(lib$raw[[key]])) lib$raw[[key]] <- layout_raw(lib$metrics, key)
  lib$raw[[key]]
}

# The number of pairs of ties that cross, per tie. Ties that share a
# person never count, since they meet at that person rather than cross.
# Above a sample's worth of ties, a fixed random sample is counted and
# scaled up, which keeps the cost bounded on dense networks.
#
# Seven hundred ties make about a quarter of a million pairs, which
# estimates the crossing rate to within a few percent and costs a tenth
# of a second. Twelve hundred cost three times as much for an estimate
# that changed which layout won in none of the networks tried.
count_crossings <- function(x, y, el, sample_size = 700) {
  m <- nrow(el)
  if (m < 2) return(0)
  pick <- if (m > sample_size) with_seed(7, sort(sample.int(m, sample_size))) else seq_len(m)
  e <- el[pick, , drop = FALSE]
  ax <- x[e[, 1]]; ay <- y[e[, 1]]; bx <- x[e[, 2]]; by <- y[e[, 2]]
  # The orientation of point r against the line through p and q. Two
  # segments cross exactly when each one's ends fall on opposite sides
  # of the other, so all four orientations are needed.
  # Expanded, (qx - px)(ry - py) - (qy - py)(rx - px) has two terms that
  # pair a segment with a point, which outer() builds as a matrix, and
  # one that depends on the segment alone, which R subtracts row by row.
  side <- function(px, py, qx, qy, rx, ry) {
    dx <- qx - px
    dy <- qy - py
    outer(dx, ry) - outer(dy, rx) - (dx * py - dy * px)
  }
  # Each matrix holds, for segment i (row) and point j (column), which
  # side of segment i the point falls on.
  s_a <- side(ax, ay, bx, by, ax, ay)
  s_b <- side(ax, ay, bx, by, bx, by)
  crosses <- (s_a * s_b < 0) & t(s_a * s_b < 0)
  k <- length(pick)
  found <- sum(crosses[upper.tri(crosses)])
  scale <- (m * (m - 1)) / (k * (k - 1))
  found * scale / m
}

# Normalized stress, on a fixed sample of people for larger networks.
# The map's scale is arbitrary, so the distances on it are first scaled
# by the factor that fits the steps best, and what remains is the error.
# Pairs that cannot reach each other are left out.
layout_stress <- function(x, y, gi, sample_size = 400) {
  n <- length(x)
  pick <- if (n > sample_size) with_seed(11, sort(sample.int(n, sample_size))) else seq_len(n)
  d <- distances(gi, v = pick, to = pick, weights = NA)
  e <- as.matrix(stats::dist(cbind(x[pick], y[pick])))
  keep <- upper.tri(d) & is.finite(d) & d > 0
  d <- d[keep]; e <- e[keep]
  if (length(d) == 0) return(NA_real_)
  a <- sum(e / d) / max(sum(e^2 / d^2), 1e-12)
  mean(((d - a * e) / d)^2)
}

# How well the groups found in the ties separate on the map, as the
# average silhouette width. One group, or a group of one everywhere,
# has nothing to separate, so the measure is left out for it.
layout_separation <- function(x, y, groups, sample_size = 600) {
  if (length(unique(groups)) < 2) return(NA_real_)
  n <- length(x)
  pick <- if (n > sample_size) with_seed(13, sort(sample.int(n, sample_size))) else seq_len(n)
  g <- groups[pick]
  if (length(unique(g)) < 2) return(NA_real_)
  sil <- cluster::silhouette(as.integer(factor(g)), stats::dist(cbind(x[pick], y[pick])))
  mean(sil[, "sil_width"])
}

# The share of people with someone else within a node's width, the
# same gap the overlap pass works to, measured in the unit square.
layout_crowding <- function(x, y, gap = 0.035) {
  n <- length(x)
  if (n < 2) return(0)
  d <- as.matrix(stats::dist(cbind(x, y)))
  diag(d) <- Inf
  mean(apply(d, 1, min) < gap)
}

# All four measures for one drawn layout. The plain graph and its tie
# list are the same for every layout of a network, so the caller can
# build them once and pass them in.
layout_quality <- function(coords, metrics, gi = as_plain_igraph(metrics$graph),
                           el = as_edgelist(gi, names = FALSE)) {
  c(crossings = count_crossings(coords$x, coords$y, el),
    stress    = layout_stress(coords$x, coords$y, gi),
    groups    = layout_separation(coords$x, coords$y, metrics$membership),
    crowding  = layout_crowding(coords$x, coords$y))
}

# Combines the measures into one score per layout, lower being better.
# Each measure is scaled from the best layout tried (zero) to the worst
# (one), so a measure on which every layout does about the same cannot
# decide the result by being on a larger scale. Group separation is the
# one where higher is better, so it is turned around first. A measure
# that is missing for this network has its weight shared among the rest.
combine_quality <- function(quality) {
  q <- quality
  q[, "groups"] <- -q[, "groups"]
  weights <- LAYOUT_WEIGHTS[colnames(q)]
  usable <- colSums(is.finite(q)) == nrow(q)
  weights[!usable] <- 0
  weights <- weights / sum(weights)
  scaled <- apply(q, 2, function(v) {
    span <- max(v) - min(v)
    if (!is.finite(span) || span < 1e-12) return(rep(0, length(v)))
    (v - min(v)) / span
  })
  scaled <- matrix(scaled, nrow = nrow(q), dimnames = dimnames(q))
  scaled[, !usable] <- 0
  as.vector(scaled %*% weights)
}

# The sentence that says why a layout was recommended, naming the
# measures it did best on and comparing it with the force layout, which
# is the layout a reader would otherwise have seen.
layout_reason <- function(best, quality, shape, compared) {
  label <- LAYOUTS$label[LAYOUTS$key == best]
  shape_note <- if (best == "tree" && shape$extra_ties == 0) {
    "The network has no loops, so a tree can show every tie without a crossing."
  } else if (best == "tree") {
    "The network has almost no loops, so a tree shows it with few crossings."
  } else if (best == "layers") {
    "Every tie runs one way and none comes back around, so the ties read top to bottom."
  } else {
    NULL
  }
  if (!is.null(shape_note)) {
    return(paste(label, "is recommended for this network.", shape_note))
  }
  if (!compared) {
    return(paste0(label, " is used because the network has more than ",
                  format(LAYOUT_COMPARE_LIMIT, big.mark = ","),
                  " people, which is too many to draw and compare every",
                  " layout before the map appears. The other layouts are",
                  " in the menu, and the Research tab can compare them."))
  }
  if (nrow(quality) == 1) {
    return(paste0(label, " is the only layout that suits a network this",
                  " small."))
  }
  q <- quality
  # A measure is named only where this layout did best and at least one
  # other did worse, since being tied with every other layout is not a
  # reason to choose it.
  leads <- function(col, higher = FALSE) {
    v <- q[, col]
    if (!all(is.finite(v))) return(FALSE)
    if (higher) v <- -v
    v[best] <= min(v) + 1e-9 && max(v) > v[best] + 1e-9
  }
  wins <- c(
    if (leads("crossings")) "the fewest crossing ties",
    if (leads("stress")) "the truest distances",
    if (leads("groups", higher = TRUE)) "the clearest groups",
    if (leads("crowding")) "the least crowding")
  why <- if (length(wins) == 0) {
    "the best balance of few crossings, true distances, clear groups, and little crowding"
  } else if (length(wins) == 1) {
    wins
  } else {
    paste(paste(wins[-length(wins)], collapse = ", "), "and", wins[length(wins)])
  }
  # The comparison with the force layout is given only when it favors
  # the recommendation, because that is the claim it supports.
  versus <- if (best != "force" && "force" %in% rownames(q) &&
                q[best, "crossings"] < q["force", "crossings"] - 1e-9) {
    sprintf(" It crosses %s ties per tie against %s for the force layout.",
            format(round(q[best, "crossings"], 2), nsmall = 2),
            format(round(q["force", "crossings"], 2), nsmall = 2))
  } else {
    ""
  }
  paste0(label, " is recommended for this network: of the ", nrow(q),
         " layouts tried it has ", why, ".", versus)
}

# Everything about the layouts of one network, built once per network.
# The drawn coordinates are kept in an environment so a layout drawn to
# compare or to show is never drawn twice, however often a reader
# cycles through the menu.
layout_library <- function(metrics, compare = NULL) {
  lib <- new.env(parent = emptyenv())
  lib$metrics <- metrics
  lib$shape <- layout_shape(metrics)
  lib$keys <- layout_choices(lib$shape)
  lib$coords <- list()
  lib$raw <- list()
  # The force layout is drawn first and unguarded. It is the layout
  # the map falls back on, so if it fails the failure is reported rather
  # than hidden behind another layout.
  lib$coords$force <- draw_layout(metrics, "force")
  lib$quality <- NULL
  lib$score <- NULL
  lib$compared <- FALSE
  # A shape with a drawing of its own decides before any measuring: a
  # tree is drawn as a tree and one way ties with no cycles as layers,
  # which is how such networks are conventionally read.
  by_shape <- intersect(c("tree", "layers"), lib$keys)
  lib$recommended <- if (length(by_shape) > 0) by_shape[1] else "force"
  lib$reason <- layout_reason(lib$recommended, NULL, lib$shape, FALSE)
  if (is.null(compare)) compare <- lib$shape$n <= LAYOUT_COMPARE_LIMIT
  if (isTRUE(compare)) layout_compare(lib)
  lib
}

# Whether a comparison can still be asked for on this network.
layout_comparable <- function(lib) {
  !isTRUE(lib$compared) && lib$shape$n <= LAYOUT_COMPARE_MAX
}

# Draws every layout that suits the network, measures each, and settles
# the recommendation. It changes the library in place and returns it.
# The comparison still runs on a tree or a one way network, so the
# table shows how the other layouts would fare beside the one its shape
# calls for.
layout_compare <- function(lib) {
  metrics <- lib$metrics
  sketches <- list()
  for (key in lib$keys) {
    # A layout that fails on this network, as the backbone can on an
    # unusual one, is dropped from the menu rather than ending the
    # comparison.
    sketch <- tryCatch(finish_raw(metrics, key, lib_raw(lib, key), separate = FALSE),
                       error = function(e) NULL)
    if (!is.null(sketch)) sketches[[key]] <- sketch
  }
  # With the raw coordinates in hand, finishing every layout for the map
  # costs a few hundredths of a second, so all of them are finished now
  # and the browser can switch between them without asking again.
  for (key in names(sketches)) {
    if (is.null(lib$coords[[key]])) {
      lib$coords[[key]] <- finish_raw(metrics, key, lib$raw[[key]])
    }
  }
  lib$keys <- names(sketches)
  gi <- as_plain_igraph(metrics$graph)
  el <- as_edgelist(gi, names = FALSE)
  quality <- do.call(rbind, lapply(sketches, layout_quality,
                                   metrics = metrics, gi = gi, el = el))
  rownames(quality) <- names(sketches)
  lib$quality <- quality
  lib$score <- stats::setNames(combine_quality(quality), names(sketches))
  by_shape <- intersect(c("tree", "layers"), lib$keys)
  lib$recommended <- if (length(by_shape) > 0) {
    by_shape[1]
  } else {
    names(sketches)[which.min(lib$score)]
  }
  lib$compared <- TRUE
  lib$reason <- layout_reason(lib$recommended, quality, lib$shape, TRUE)
  invisible(lib)
}

# The coordinates for one layout, drawn on first use. "auto" stands for
# the recommendation, and a layout that does not suit this network
# falls back to it, so a choice carried over from another network can
# never leave the map empty.
layout_coords <- function(lib, key) {
  key <- resolve_layout(lib, key)
  if (is.null(lib$coords[[key]])) {
    drawn <- tryCatch(finish_raw(lib$metrics, key, lib_raw(lib, key)),
                      error = function(e) NULL)
    if (is.null(drawn)) {
      lib$keys <- setdiff(lib$keys, key)
      return(lib$coords[[lib$recommended]])
    }
    lib$coords[[key]] <- drawn
  }
  lib$coords[[key]]
}

resolve_layout <- function(lib, key) {
  if (!is.character(key) || length(key) != 1 || !key %in% lib$keys) {
    return(lib$recommended)
  }
  key
}

# The menu for this network. The first entry is the recommendation,
# named so the reader knows which layout it is.
#
# The first entry names the recommendation by a short name, since the
# full one does not fit beside "Recommended" in a menu of ordinary width.
LAYOUT_SHORT <- c(force = "Force", stress = "Stress", kk = "Kamada Kawai",
                  groups = "Groups apart", rings = "Rings", circle = "Circle",
                  backbone = "Backbone", tree = "Tree", layers = "Layers")
layout_menu <- function(lib) {
  labels <- LAYOUTS$label[match(lib$keys, LAYOUTS$key)]
  c(stats::setNames("auto", paste0("Recommended: ", LAYOUT_SHORT[[lib$recommended]])),
    stats::setNames(lib$keys, labels))
}

# The comparison as a table for the Research tab, best first.
layout_table <- function(lib) {
  if (is.null(lib$quality)) return(NULL)
  q <- lib$quality
  ord <- order(lib$score)
  tibble(
    layout = LAYOUTS$label[match(rownames(q), LAYOUTS$key)][ord],
    crossings_per_tie = round(q[ord, "crossings"], 3),
    distance_error = round(q[ord, "stress"], 3),
    group_separation = round(q[ord, "groups"], 3),
    crowded_share = round(q[ord, "crowding"], 3),
    score = round(lib$score[ord], 3),
    recommended = rownames(q)[ord] == lib$recommended
  )
}

# Runs a step with a progress note on screen when it may take long
# enough to be noticed, and quietly otherwise. A step this short needs
# no note on a small network, and a note that flashes for a moment is
# more distracting than none.
with_progress_note <- function(show, message, expr) {
  if (isTRUE(show) && !is.null(shiny::getDefaultReactiveDomain())) {
    shiny::withProgress(message = message, value = 0.5, expr)
  } else {
    expr
  }
}

# Every finished layout the library holds, in the form the browser keeps
# them: coordinates rounded to five places, which is a hundredth of a
# pixel on any screen, keyed by layout. The browser switches among these
# without a round trip to the server.
layouts_wire <- function(lib) {
  lapply(lib$coords[intersect(lib$keys, names(lib$coords))], function(xy) {
    list(x = round(xy$x, 5), y = round(xy$y, 5))
  })
}

# What the browser needs to name each layout as it arrives: the label,
# the one line description, and which layout "Recommended" stands for.
layouts_meta <- function(lib) {
  rows <- LAYOUTS[LAYOUTS$key %in% lib$keys, ]
  list(recommended = lib$recommended,
       info = lapply(seq_len(nrow(rows)), function(i) {
         list(key = rows$key[i], label = rows$label[i], about = rows$about[i])
       }))
}
