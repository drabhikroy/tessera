# network_math.R
# Everything quantitative lives here, written as tidygraph pipelines. The
# graph travels as a tbl_graph whose node table carries every measure the
# app reports, so downstream code reads columns instead of calling igraph.
# All measures are classical and auditable. No language model is involved
# anywhere in this file.
#
# Copyright Abhik Roy. Released under the PolyForm Noncommercial
# License 1.0.0. See LICENSE.md.

suppressPackageStartupMessages({
  library(tidygraph)
  library(dplyr)
  library(tidyr)
  library(purrr)
  library(tibble)
})

# Runs one expression under a fixed random seed, then puts the session's
# random state back exactly as it was. Louvain and Leiden break ties at
# random, so without this the same file could group into five
# communities on one load and six on another, depending only on what
# ran before. Restoring the earlier state keeps this from quietly fixing
# the randomness of everything that runs afterward.
with_seed <- function(seed, expr) {
  had <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
  old <- if (had) get(".Random.seed", envir = globalenv()) else NULL
  on.exit({
    if (had) {
      assign(".Random.seed", old, envir = globalenv())
    } else if (exists(".Random.seed", envir = globalenv(), inherits = FALSE)) {
      rm(".Random.seed", envir = globalenv())
    }
  })
  set.seed(seed)
  expr
}

# Build an undirected weighted tbl_graph from an edge table and an
# optional node table. Ties are undirected because the interpretation
# layer speaks about working relationships, and a directed reading would
# need different prose.
build_graph <- function(edges, nodes = NULL) {
  stopifnot(is.data.frame(edges), ncol(edges) >= 2)
  ed <- tibble(
    from = trimws(as.character(edges[[1]])),
    to   = trimws(as.character(edges[[2]]))
  )
  # A third column, when present, is read as tie weight. Anything that
  # fails numeric conversion falls back to 1 so a stray text cell cannot
  # sink the whole upload.
  ed <- ed |>
    mutate(
      weight = if (ncol(edges) >= 3) {
        suppressWarnings(as.numeric(edges[[3]]))
      } else {
        1
      },
      # An infinite strength is as unusable as a word, and the
      # eigenvector calculation cannot run with one, so it is treated
      # the same way.
      weight = if_else(is.na(weight) | !is.finite(weight) | weight <= 0,
                       1, weight)
    ) |>
    filter(from != "", to != "", from != to)
  if (nrow(ed) == 0) stop("No usable ties were found in the file.")

  # Strengths past about 1e20 put the force layout out of floating point
  # range. The groups and every measure read
  # strengths relative to one another, so scaling them all down by one
  # factor leaves those unchanged while keeping the arithmetic finite.
  # The force layout does depend on scale, so positions can shift, which
  # is why the flag lets the screen say that it happened.
  strength_ceiling <- 1e9
  rescaled <- max(ed$weight) > strength_ceiling
  if (rescaled) ed$weight <- ed$weight / max(ed$weight) * strength_ceiling

  # A directed copy is kept whenever the source says the ties have a
  # direction. Every measure and the grouping run on the undirected
  # graph, because that is what the prose in this app is about, and the
  # directed copy exists for the dyad and triad census alone, which is
  # the one place direction changes the answer rather than the wording.
  directed_source <- isTRUE(attr(edges, "directed"))

  g <- as_tbl_graph(ed, directed = FALSE) |>
    # Parallel ties collapse into one tie whose weight is the sum.
    # Repeated contact reads naturally as a stronger relationship.
    convert(to_simple) |>
    activate(edges) |>
    mutate(weight = map_dbl(.orig_data, ~ sum(.x$weight))) |>
    select(from, to, weight) |>
    activate(nodes)

  if (!is.null(nodes) && is.data.frame(nodes) && ncol(nodes) >= 2) {
    given <- tibble(
      name        = trimws(as.character(nodes[[1]])),
      given_group = trimws(as.character(nodes[[2]]))
    )
    g <- g |> left_join(given, by = "name")
  }

  attr(g, "weights_rescaled") <- rescaled

  # The directed copy rides along on the graph rather than being
  # returned beside it, so every existing caller keeps working and only
  # the census has to know it exists.
  if (directed_source) {
    attr(g, "digraph") <- igraph::simplify(
      igraph::graph_from_data_frame(as.data.frame(ed[, c("from", "to")]),
                                    directed = TRUE),
      remove.multiple = TRUE, remove.loops = TRUE)
  }
  g
}

# One pipeline adds every per person measure as node columns, then the
# whole network numbers are read off the finished graph. Returning one
# list keeps the server logic to a lookup rather than a recomputation.
compute_metrics <- function(g) {
  # Held before the pipeline below, since the verbs that follow rebuild
  # the graph object and drop anything hanging off it.
  digraph <- attr(g, "digraph")
  n <- igraph::gorder(g)
  if (n < 2) stop("The network needs at least two people.")

  scored <- g |>
    activate(nodes) |>
    mutate(
      degree  = centrality_degree(),
      tie_sum = centrality_degree(weights = weight),
      between = centrality_betweenness(weights = NULL, normalized = TRUE),
      # Harmonic closeness is defined even when the network is in pieces,
      # which uploaded real data often is. Plain closeness returns NaN
      # there. The igraph call runs inside the pipeline through .G() so
      # no extra package is needed.
      close   = igraph::harmonic_centrality(.G(), weights = NA,
                                            normalized = TRUE),
      eigen   = centrality_eigen(weights = weight),
      group   = with_seed(42, group_louvain(weights = weight)),
      piece   = group_components(),
      # Cut nodes are the single points of failure: remove one and the
      # network falls apart. This is the fragility story in one column.
      is_cut  = node_is_cut()
    )

  nd <- scored |> as_tibble()
  piece_sizes <- nd |> count(piece, sort = TRUE)
  giant <- scored |>
    filter(piece == piece_sizes$piece[1])

  list(
    graph        = scored,
    # Present only when the source declared a direction. The census
    # reads it; nothing else does.
    digraph      = digraph,
    node_table   = nd,
    n            = n,
    m            = igraph::gsize(g),
    density      = igraph::edge_density(g),
    n_components = nrow(piece_sizes),
    giant_share  = piece_sizes$n[1] / n,
    diameter     = with_graph(giant, graph_diameter(weights = NULL)),
    mean_dist    = with_graph(giant, graph_mean_dist(weights = NULL)),
    modularity   = with_graph(scored, graph_modularity(group = group, weights = weight)),
    n_groups     = n_distinct(nd$group),
    cut_ids      = nd |> filter(is_cut) |> pull(name),
    names        = nd$name,
    degree       = nd$degree,
    betweenness  = nd$between,
    closeness    = nd$close,
    eigenvector  = nd$eigen,
    membership   = nd$group
  )
}

# The layout, in three passes rather than one.
#
# A plain force directed layout puts every node where the forces settle
# and stops, which produces the picture people recognize from a default
# graph plot: one dense knot in the middle, a few nodes flung wide, and
# clusters that overlap because nothing in the model knows they are
# clusters. Two corrections follow the force pass.
#
# The first pulls each community toward its own center of mass, so
# groups the analysis already found end up as groups the eye can see.
# This changes nothing about the numbers; the grouping is computed from
# the ties and the layout is only being asked to agree with it.
#
# The second separates nodes that landed on top of one another. A force
# layout has no notion of how large a node is going to be, so nodes that
# are far apart in the model can still overlap on screen once they are
# given a radius.
#
# The seed matters: the same data should land in the same picture every
# time, or people lose their sense of place in the map. Coordinates come
# back scaled to the unit square.
compute_layout <- function(g, seed = 42) {
  set.seed(seed)
  # igraph's own force layout, called directly. ggraph's create_layout()
  # makes the same call with the same random numbers and returns the
  # same coordinates, checked to the last digit, but builds a table
  # around them first, which cost more than the layout itself on a small
  # network and is paid on every change of layout.
  weights <- igraph::E(g)$weight
  xy <- igraph::layout_with_fr(g, weights = weights, grid = fr_grid(g))
  groups <- igraph::vertex_attr(g, "group")
  finish_layout(xy[, 1], xy[, 2],
                if (is.null(groups)) NULL else as.integer(groups), pull = 0.20)
}

# Whether igraph's force layout should use its grid. Without the grid
# every pair of people repels every other on every step; with it, only
# people in nearby cells do, which is what lets a large network lay out
# in a fraction of a second. igraph switches on its own past a thousand
# people. Small networks keep the exact version, which costs nothing at
# that size, and from three hundred people on the grid is used.
fr_grid <- function(g) {
  if (igraph::vcount(g) > 300) "grid" else "nogrid"
}

# Every pair of people closer than `gap`, as a two column matrix of
# positions, each pair once. The plane is cut into square cells one gap
# wide, so a close pair always sits in the same cell or in neighboring
# ones. Each person is matched against their own cell and four of its
# neighbors (right, below left, below, below right), which covers every
# neighboring pair exactly once; the other four directions would find
# the same pairs from the other end. Everything is done on whole
# vectors, so the cost grows with the number of people rather than with
# the number of pairs, and the answer is the same set of pairs a full
# comparison of everyone with everyone gives.
close_pairs <- function(x, y, gap) {
  cx <- floor(x / gap)
  cy <- floor(y / gap)
  ids <- seq_along(x)
  key <- function(a, b) a * 1e7 + b
  by_cell <- split(ids, key(cx, cy))
  found_i <- vector("list", 5)
  found_j <- vector("list", 5)
  offsets <- list(c(0, 0), c(1, 0), c(-1, 1), c(0, 1), c(1, 1))
  for (k in seq_along(offsets)) {
    o <- offsets[[k]]
    members <- by_cell[as.character(key(cx + o[1], cy + o[2]))]
    i <- rep(ids, lengths(members))
    j <- unlist(members, use.names = FALSE)
    # Within one cell each pair would otherwise be found twice, and each
    # person would be paired with themselves.
    if (k == 1) {
      keep <- i < j
      i <- i[keep]
      j <- j[keep]
    }
    found_i[[k]] <- i
    found_j[[k]] <- j
  }
  i <- unlist(found_i, use.names = FALSE)
  j <- unlist(found_j, use.names = FALSE)
  if (length(i) == 0) return(matrix(integer(0), ncol = 2))
  near <- (x[j] - x[i])^2 + (y[j] - y[i])^2 < gap^2
  cbind(i[near], j[near])
}

# Passes two and three, shared by every layout the map offers. The pull
# toward each group's center belongs to the force layout alone, since a
# circle, a tree, or a set of rings has a geometry of its own that the
# pull would bend; the overlap pass helps all of them, because any
# layout can put two people in the same spot.
#
# `separate` turns the overlap pass off. The layout comparison measures
# every candidate before that pass, since only the layout actually shown
# needs it.
finish_layout <- function(x, y, groups = NULL, pull = 0, separate = TRUE) {
  if (is.null(groups)) groups <- rep(1L, length(x))

  # Pass two: gather each group around its own center. A fifth of the
  # way is enough to read as a group without collapsing it into a blob
  # or hiding the ties that cross between groups.
  if (pull > 0) {
    cx <- stats::ave(x, groups)
    cy <- stats::ave(y, groups)
    sizes <- stats::ave(rep(1, length(x)), groups, FUN = length)
    move <- sizes >= 2
    x[move] <- x[move] + (cx[move] - x[move]) * pull
    y[move] <- y[move] + (cy[move] - y[move]) * pull
  }

  # Pass three: push apart anything closer than a node width. Each round
  # finds every close pair at once and moves each person by the sum of
  # their pushes, half the shortfall per pair, so the whole round is a
  # handful of vector operations rather than a walk through the people
  # one at a time. Ten rounds clear the overlaps a layout leaves and are
  # few enough that the picture is still the one the layout produced.
  # Measured against the earlier walk, this leaves fewer close pairs on
  # every network tried and runs ten to fifty times faster.
  span <- max(max(x) - min(x), max(y) - min(y), 1e-9)
  gap_share <- 0.035
  floor_gap <- span * gap_share
  n <- length(x)
  # A square one span wide holds about (1 / 0.035)^2, or 816, nodes at
  # this spacing. Past that the pass cannot succeed: there is no room
  # for everyone at that distance, so pushing only shuffles the crowd.
  # So it runs only while the map has room for what it promises.
  capacity <- floor((1 / gap_share)^2)
  if (separate && n > 1 && n <= capacity) {
    for (round in seq_len(10)) {
      pairs <- close_pairs(x, y, floor_gap)
      if (nrow(pairs) == 0) break
      i <- pairs[, 1]
      j <- pairs[, 2]
      dx <- x[j] - x[i]
      dy <- y[j] - y[i]
      d <- sqrt(dx * dx + dy * dy)
      # Two people on exactly the same spot have no direction to part
      # along. Each such pair is given one from its own two positions in
      # the list, spaced by the golden angle, so the result is the same
      # on every run without drawing random numbers.
      same <- d < 1e-9
      if (any(same)) {
        angle <- 2.399963 * i[same] + j[same]
        dx[same] <- cos(angle) * floor_gap
        dy[same] <- sin(angle) * floor_gap
        d[same] <- floor_gap
      }
      shift <- (floor_gap - d) / 2
      ux <- dx / d * shift
      uy <- dy / d * shift
      who <- c(i, j)
      x <- x + tabulate_sum(who, c(-ux, ux), n)
      y <- y + tabulate_sum(who, c(-uy, uy), n)
    }
  }

  tibble(x = x, y = y) |>
    mutate(
      x = (x - min(x)) / max(max(x) - min(x), 1e-9),
      y = (y - min(y)) / max(max(y) - min(y), 1e-9)
    )
}

# The sum of `value` for each position 1 to n, zero where none falls.
tabulate_sum <- function(index, value, n) {
  out <- numeric(n)
  sums <- rowsum(value, index, reorder = TRUE)
  out[as.integer(rownames(sums))] <- sums[, 1]
  out
}

# The shortest route between two people, if there is one. Returns the
# people along it in order and the ties between them.
#
# This is the question people ask of a network diagram more than any
# other, and it is the one a picture answers worst: with fifty people on
# screen, tracing a path by eye is guesswork. The answer is exact and
# the map can show it.
shortest_route <- function(metrics, from_name, to_name) {
  gi <- as.igraph(metrics$graph)
  names_all <- metrics$names
  a <- match(from_name, names_all)
  b <- match(to_name, names_all)
  if (is.na(a) || is.na(b)) {
    return(list(ok = FALSE, message = "One of those names is not here."))
  }
  if (a == b) {
    return(list(ok = FALSE, message = "Those are the same person."))
  }
  path <- suppressWarnings(
    igraph::shortest_paths(gi, from = a, to = b, weights = NA,
                           output = "vpath")$vpath[[1]])
  ids <- as.integer(path)
  if (length(ids) < 2) {
    return(list(ok = FALSE, message = paste0(
      from_name, " and ", to_name,
      " are in separate pieces of this network, so no route connects",
      " them.")))
  }
  # The ties along the route, as from and to pairs in the order walked.
  steps <- lapply(seq_len(length(ids) - 1), function(i) {
    list(from = ids[i], to = ids[i + 1])
  })
  list(ok = TRUE, ids = ids, steps = steps,
       names = names_all[ids],
       length = length(ids) - 1)
}

# Groups are renumbered by size so group 1 is always the largest. The
# glyph system pairs twelve shapes with three fill variants across
# twelve colors, so thirty six groups stay visually distinct before any
# repetition. Anything past that shares the final bucket, which is rare
# enough in real data to be an honest simplification.
relabel_groups <- function(membership, cap = 36) {
  # Order groups by size, largest first, breaking ties by the original
  # group number. Ranking on size alone would give equally sized
  # communities the same label and quietly merge distinct groups on the
  # map and in the key, so the tie break is what keeps them separate.
  sizes <- tibble(old = membership) |>
    count(old, name = "members") |>
    arrange(desc(members), old) |>
    mutate(new = pmin(row_number(), cap + 1L))

  tibble(old = membership) |>
    left_join(sizes, by = "old") |>
    pull(new) |>
    as.integer()
}

# The complete package the browser needs to draw and describe the map.
graph_payload <- function(metrics, layout) {
  nd <- metrics$node_table |>
    bind_cols(layout) |>
    mutate(
      id      = row_number(),
      label   = name,
      between = round(between, 4),
      close   = round(close, 4),
      eigen   = round(eigen, 4),
      group   = relabel_groups(group)
    ) |>
    select(id, label, x, y, degree, between, close, eigen, group, is_cut)

  ed <- metrics$graph |>
    activate(edges) |>
    as_tibble() |>
    select(from, to, weight)

  # Two properties of a tie that the map can show and the numbers
  # cannot. A bridge is a tie whose removal would break the network into
  # more pieces than before, so it is the only route between what sits
  # on either side of it. A crossing tie joins two different groups.
  #
  # These are the ties Granovetter's argument is about: the ones that
  # carry anything new into a cluster, and the ones a network loses
  # first and misses most. They are worth marking because a reader
  # cannot find them by looking, and no per person score points at them.
  gi <- as.igraph(metrics$graph)
  bridge_ids <- tryCatch(igraph::bridges(gi), error = function(e) integer(0))
  ed$bridge <- seq_len(nrow(ed)) %in% as.integer(bridge_ids)
  groups <- nd$group
  ed$crossing <- groups[ed$from] != groups[ed$to]

  list(nodes = as.data.frame(nd), edges = as.data.frame(ed),
       meta = list(n = metrics$n, m = metrics$m,
                   n_groups = n_distinct(nd$group),
                   n_bridges = sum(ed$bridge),
                   n_crossing = sum(ed$crossing)))
}

# Shiny serializes data frames column wise on the websocket, which is not
# what the renderer reads. payload_wire() converts each table to a list of
# row records right before sending, so the browser receives an array of
# objects. R side consumers keep working with the data frames above.
payload_wire <- function(payload) {
  df_rows <- function(df) {
    lapply(seq_len(nrow(df)), function(i) as.list(df[i, , drop = FALSE]))
  }
  list(nodes = df_rows(payload$nodes), edges = df_rows(payload$edges),
       meta = payload$meta, layouts = payload$layouts)
}
