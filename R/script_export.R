# script_export.R
# The reproducible script, in two dialects. It is real code rather than
# a description of the method, so a researcher leaves with the analysis
# intact, and with every view of the map the app can draw.
#
# Copyright Abhik Roy. Released under the PolyForm Noncommercial
# License 1.0.0. See LICENSE.md.
#
# The igraph version is the shortest path from an edge list to the same
# numbers this app reports, and its maps are drawn with igraph's own
# plot. The tidy version does the same work through tidygraph and
# ggraph, which is what this app itself uses, and draws each map as a
# ggplot a reader can restyle and save.
#
# Both are offered because the choice is not about which is better. A
# reader dropping the script into an existing igraph analysis wants the
# first; a reader who works in the tidyverse and would otherwise spend
# an hour rewriting it wants the second.
#
# Each dialect draws all five views the map offers: the groups found in
# the ties, core and periphery, positions, a property from the people
# file, and who is cut off when people leave. The view on screen when
# the script was written is drawn last, so it is the one left showing
# in the plot pane. The groupings themselves are computed by helper
# functions written once and shared by both dialects, so the two
# scripts cannot disagree about who is in the core or which position a
# person holds.

# A value from the page or from a reader's file, written as an R string
# literal. People's names and column names end up inside code a reader
# is told to run, so quotes and backslashes are escaped, line breaks
# become escape sequences, and any other control character is dropped.
# Nothing written this way can end the string early.
r_string <- function(x) {
  x <- enc2utf8(as.character(x))
  x <- gsub("\\", "\\\\", x, fixed = TRUE)
  x <- gsub("\"", "\\\"", x, fixed = TRUE)
  x <- gsub("\n", "\\n", x, fixed = TRUE)
  x <- gsub("\r", "\\r", x, fixed = TRUE)
  x <- gsub("\t", "\\t", x, fixed = TRUE)
  x <- gsub("[[:cntrl:]]", "", x)
  paste0("\"", x, "\"")
}

# A character vector as R code, one entry per line once there are more
# than a few, so a long list of names stays readable in the script.
r_vector <- function(x) {
  if (length(x) == 0) return("character(0)")
  items <- r_string(x)
  if (length(items) <= 3) return(paste0("c(", paste(items, collapse = ", "), ")"))
  paste0("c(\n", paste0("  ", items, collapse = ",\n"), "\n)")
}

# The palette written into the script, so its maps carry the colors the
# reader chose in the app. An unknown name falls back to the standard
# palette rather than writing nothing.
script_palette <- function(palette) {
  if (!is.character(palette) || length(palette) != 1 ||
      !palette %in% names(figure_palettes)) {
    palette <- "standard"
  }
  colors <- r_string(figure_palettes[[palette]])
  rows <- split(colors, ceiling(seq_along(colors) / 4))
  paste0("palette <- c(",
         paste(vapply(rows, paste, "", collapse = ", "), collapse = ",\n             "),
         ")")
}

# The helpers both dialects share. They use only base R and igraph,
# called with the igraph:: prefix so the tidy script needs no
# library(igraph) of its own. Each is the method the app uses, written
# out so a reader can read it, cite it, and check it.
#
# The text is returned as a character vector of lines rather than one
# string, so each dialect can splice it in among its own lines and the
# helpers appear once, in the same place, in both scripts.
#
# Two choices here differ on purpose from the app's own code. The
# helpers take a plain igraph object and return one value per person in
# vertex order, which is what both a vertex attribute and a mutate()
# column need. And the size limits the app applies to keep a session
# responsive are left out, since a reader running the script on their
# own machine can decide for themselves how long to wait.
script_helpers <- function() {
  c(
    "# Categories ordered by size, the largest first, with people the",
    "# people file does not describe placed last. This is how the app",
    "# numbers every grouping, so the first color and shape go to the",
    "# largest category in both. A view whose categories have a meaning",
    "# of their own, such as core before periphery, passes its order.",
    "by_size <- function(x, last = \"Not recorded\", levels = NULL) {",
    "  if (!is.null(levels)) return(factor(x, levels = levels[levels %in% x]))",
    "  if (is.factor(x)) return(droplevels(x))",
    "  x <- as.character(x)",
    "  counts <- sort(table(x[x != last]), decreasing = TRUE)",
    "  levels <- names(counts)",
    "  if (any(x == last)) levels <- c(levels, last)",
    "  factor(x, levels = levels)",
    "}",
    "",
    "# The groups found in the ties, named the way the app names them:",
    "# Group 1 is the largest.",
    "group_label <- function(membership) {",
    "  f <- by_size(membership)",
    "  factor(paste(\"Group\", as.integer(f)),",
    "         levels = paste(\"Group\", seq_len(nlevels(f))))",
    "}",
    "",
    "# Core and periphery (Borgatti and Everett 1999). The ideal is a core",
    "# whose members are all tied to each other and a periphery whose",
    "# members are not tied to each other at all. The fit is the",
    "# correlation between the network and that ideal over the cells",
    "# inside the core and inside the periphery.",
    "core_fit <- function(n, k, core_ties, peri_ties) {",
    "  cells <- k * (k - 1) + (n - k) * (n - k - 1)",
    "  ideal <- k * (k - 1)",
    "  observed <- core_ties + peri_ties",
    "  spread <- observed * (cells - observed) * ideal * (cells - ideal)",
    "  if (!is.finite(spread) || spread <= 0) return(-Inf)",
    "  (cells * core_ties - observed * ideal) / sqrt(spread)",
    "}",
    "",
    "# People are ordered by degree and every cut point is tried, then",
    "# single moves across the boundary are tried until none improves the",
    "# fit. Returns TRUE for each person in the core.",
    "core_split <- function(g) {",
    "  adj <- igraph::as_adjacency_matrix(g, sparse = FALSE) != 0",
    "  adj <- (adj | t(adj)) * 1",
    "  diag(adj) <- 0",
    "  n <- nrow(adj)",
    "  if (n < 4 || sum(adj) == 0) return(rep(FALSE, n))",
    "  ord <- order(-rowSums(adj), igraph::V(g)$name)",
    "  sums <- t(apply(apply(adj[ord, ord], 2, cumsum), 1, cumsum))",
    "  total <- sums[n, n]",
    "  fits <- vapply(2:(n - 2), function(k) {",
    "    core_fit(n, k, sums[k, k], total - 2 * sums[k, n] + sums[k, k])",
    "  }, numeric(1))",
    "  k <- which.max(fits) + 1",
    "  in_core <- seq_len(n) %in% ord[seq_len(k)]",
    "  best <- max(fits)",
    "  to_core <- as.vector(adj %*% in_core)",
    "  to_peri <- rowSums(adj) - to_core",
    "  core_ties <- sum(adj[in_core, in_core])",
    "  peri_ties <- sum(adj[!in_core, !in_core])",
    "  improved <- TRUE",
    "  rounds <- 0",
    "  while (improved && rounds < 50) {",
    "    improved <- FALSE",
    "    rounds <- rounds + 1",
    "    for (v in seq_len(n)) {",
    "      joining <- !in_core[v]",
    "      k_new <- if (joining) k + 1 else k - 1",
    "      if (k_new < 2 || k_new > n - 2) next",
    "      c_new <- core_ties + if (joining) 2 * to_core[v] else -2 * to_core[v]",
    "      p_new <- peri_ties + if (joining) -2 * to_peri[v] else 2 * to_peri[v]",
    "      f <- core_fit(n, k_new, c_new, p_new)",
    "      if (is.finite(f) && f > best + 1e-9) {",
    "        in_core[v] <- joining",
    "        k <- k_new; core_ties <- c_new; peri_ties <- p_new; best <- f",
    "        step <- if (joining) adj[, v] else -adj[, v]",
    "        to_core <- to_core + step",
    "        to_peri <- to_peri - step",
    "        improved <- TRUE",
    "      }",
    "    }",
    "  }",
    "  in_core",
    "}",
    "",
    "# Structural equivalence positions (Lorrain and White 1971, Burt",
    "# 1976). Two people share a position when they are tied to the same",
    "# others. Rows of ties are correlated, clustered by average linkage,",
    "# and cut at the number of positions with the best average",
    "# silhouette (Rousseeuw 1987). With direction, a person's profile is",
    "# who they send to and who they receive from, side by side, so a",
    "# person everyone asks and a person who asks everyone do not land",
    "# together. Needs the cluster package, which ships with R.",
    "position_split <- function(g, directed_graph = NULL, max_positions = 8) {",
    "  profile <- igraph::as_adjacency_matrix(g, sparse = FALSE)",
    "  if (!is.null(directed_graph)) {",
    "    a <- igraph::as_adjacency_matrix(directed_graph, sparse = FALSE)",
    "    who <- igraph::V(g)$name",
    "    a <- a[match(who, rownames(a)), match(who, colnames(a))]",
    "    profile <- cbind(a, t(a))",
    "  }",
    "  profile <- (profile != 0) * 1",
    "  n <- nrow(profile)",
    "  top <- min(max_positions, floor(n / 3))",
    "  if (top < 2 || sum(profile) == 0) {",
    "    return(factor(rep(\"Position 1\", n)))",
    "  }",
    "  flat <- apply(profile, 1, stats::sd) == 0",
    "  if (any(flat)) {",
    "    profile[flat, 1] <- profile[flat, 1] + 1e-6 * seq_len(sum(flat))",
    "  }",
    "  similarity <- suppressWarnings(stats::cor(t(profile)))",
    "  similarity[!is.finite(similarity)] <- 0",
    "  distance <- stats::as.dist(1 - similarity)",
    "  tree <- stats::hclust(distance, method = \"average\")",
    "  widths <- vapply(2:top, function(k) {",
    "    cut <- stats::cutree(tree, k = k)",
    "    if (length(unique(cut)) < 2) return(-Inf)",
    "    mean(cluster::silhouette(cut, distance)[, \"sil_width\"])",
    "  }, numeric(1))",
    "  raw <- stats::cutree(tree, k = which.max(widths) + 1)",
    "  sizes <- sort(table(raw), decreasing = TRUE)",
    "  codes <- match(raw, as.integer(names(sizes)))",
    "  factor(paste(\"Position\", codes),",
    "         levels = paste(\"Position\", seq_along(sizes)))",
    "}",
    "",
    "# One column of the people file as a category per person in the",
    "# network. The first column holds the names the edge list uses.",
    "# Blank cells, and people the file does not list, read as Not",
    "# recorded, and a name listed twice keeps its first row.",
    "people_category <- function(people, names, property) {",
    "  key <- trimws(as.character(people[[1]]))",
    "  value <- trimws(as.character(people[[property]]))",
    "  value[is.na(value) | !nzchar(value) |",
    "          value %in% c(\"NA\", \"N/A\", \"na\", \"n/a\")] <- \"Not recorded\"",
    "  first <- !duplicated(key)",
    "  out <- value[first][match(names, key[first])]",
    "  out[is.na(out)] <- \"Not recorded\"",
    "  out",
    "}",
    "",
    "# Who is taken out, who is cut off as a result, and who is still",
    "# connected. Cut off means in the largest piece of the network",
    "# before and outside it after. A person who was already off on their",
    "# own has not lost anything, so is counted as still connected.",
    "removal_status <- function(g, removed) {",
    "  names <- igraph::V(g)$name",
    "  removed <- intersect(removed, names)",
    "  status <- rep(\"Still connected\", length(names))",
    "  if (length(removed) == 0) return(status)",
    "  main <- function(h) {",
    "    if (igraph::vcount(h) == 0) return(character(0))",
    "    comp <- igraph::components(h)",
    "    igraph::V(h)$name[comp$membership == which.max(comp$csize)]",
    "  }",
    "  after <- igraph::delete_vertices(g, which(names %in% removed))",
    "  stranded <- setdiff(intersect(main(g), setdiff(names, removed)),",
    "                      main(after))",
    "  status[names %in% stranded] <- \"Cut off\"",
    "  status[names %in% removed] <- \"Removed\"",
    "  factor(status, levels = c(\"Removed\", \"Cut off\", \"Still connected\"))",
    "}"
  )
}

# The lines that say which people file and column to read, and who to
# take out. These are the only places a reader's own data reaches the
# script, and both go through r_string.
#
# These lines sit near the top of the script, ahead of the helpers, so a
# reader changing which file to read or who to take out finds every
# setting in one place and does not have to scroll through the methods.
script_inputs <- function(property, removed, directed) {
  # Direction is a fact about the network on screen, so it is written as
  # a plain TRUE or FALSE; nothing from the page reaches this line.
  c(
    "# Whether the ties have a direction. The app reads it from the file",
    "# format; a CSV cannot say, so it is set here. Every measure reads",
    "# ties without direction, as the app does, and positions use it.",
    paste0("directed <- ", if (isTRUE(directed)) "TRUE" else "FALSE"),
    "",
    "# The people file is optional. Its first column holds the names the",
    "# edge list uses and every other column describes each person. The",
    "# property view is drawn only when the file is found.",
    "people_file <- \"your_people.csv\"",
    if (is.null(property)) {
      c("# Leave as NA to use the file's second column.",
        "property <- NA")
    } else {
      paste0("property <- ", r_string(property))
    },
    "",
    "# The people taken out in the app's What if view. Add or remove",
    "# names to try other departures; leave it empty to skip that view.",
    paste0("removed <- ", r_vector(removed))
  )
}

# Reads the people file in either dialect. The property falls back to
# the second column when none was chosen or the column is not there.
#
# The file is read with check.names off so a column called "Home site"
# keeps its space and matches the property name the app showed, and a
# missing file leaves people NULL, which every later block checks before
# it touches the property view.
script_read_people <- function() {
  c(
    "people <- NULL",
    "if (file.exists(people_file)) {",
    "  people <- read.csv(people_file, stringsAsFactors = FALSE,",
    "                     check.names = FALSE)",
    "  if (is.na(property) || !property %in% names(people)) {",
    "    property <- names(people)[2]",
    "  }",
    "}"
  )
}

# The five views in the order they are drawn, with the one on screen
# moved to the end. Each entry is the column holding the category and
# the title the map is given.
#
# A third entry carries any extra arguments for draw_map(): a fixed
# order for core and periphery, and a fixed order and colors of their
# own for the What if view. The other views order their categories by
# size, as the app does.
script_views <- function(color_by) {
  views <- list(
    detected  = c("group_name", "\"Groups in the ties\"", ""),
    core      = c("core", "\"Core and periphery\"",
                  ", levels = c(\"Core\", \"Periphery\")"),
    positions = c("position", "\"Positions\"", ""),
    attribute = c("attribute", "tools::toTitleCase(property)", ""),
    what_if   = c("status", "\"What if someone leaves\"",
                  ", levels = status_levels, colors = status_colors")
  )
  current <- if (is.character(color_by) && length(color_by) == 1 &&
                 startsWith(color_by, "attr:")) {
    "attribute"
  } else if (isTRUE(color_by %in% c("core", "positions"))) {
    color_by
  } else {
    "detected"
  }
  # The current view is moved rather than drawn twice, so a reader paging
  # back through the plot history sees each view exactly once.
  order <- c(setdiff(names(views), current), current)
  views[order]
}

# The lines that place everyone, for the layout on screen. Each is the
# same call the app makes (see R/layouts.R), written for a reader, with
# igraph's functions named in full in the tidy dialect, which does not
# attach igraph. The result is a two column matrix called xy in the
# graph's own order, which each dialect then plots. The app's last
# step, nudging apart people who overlap, is left out: it is a fix for
# the screen, and a reader resizing a plot can space it as they like.
script_layout_lines <- function(key, dialect) {
  p <- if (dialect == "tidy") "igraph::" else ""
  body <- switch(key,
    stress = c(
      "# Past 600 people the app uses graphlayouts::layout_with_sparse_stress(),",
      "# a faster approximation, on each piece of the network; this is the",
      "# full method, which gives the same kind of picture more slowly.",
      "xy <- graphlayouts::layout_with_stress(g, weights = NA)"),
    kk = c("# Strengths are left out, since igraph reads them as distances here.",
           sprintf("xy <- %slayout_with_kk(g, weights = NA)", p)),
    groups = c(
      "# Ties inside a group pull eight times as hard as ties between groups.",
      sprintf("ends <- %sas_edgelist(g, names = FALSE)", p),
      sprintf("inside <- %sV(g)$group[ends[, 1]] == %sV(g)$group[ends[, 2]]", p, p),
      sprintf("xy <- %slayout_with_fr(g, weights = ifelse(inside, 8, 1))", p)),
    rings = c(
      "# Up to four bands of connectedness, the most connected in the middle.",
      "# Each person keeps the direction a force layout gives them from the",
      "# center, moves onto their band's ring, and the people on each ring",
      "# are then spaced evenly in that same order.",
      sprintf("connections <- %sdegree(g)", p),
      "cuts <- unique(quantile(connections, c(0, 0.5, 0.8, 0.95, 1), type = 1))",
      "band <- if (length(cuts) > 1) {",
      "  as.integer(cut(connections, cuts, include.lowest = TRUE))",
      "} else {",
      "  rep(1L, length(connections))",
      "}",
      "top <- max(band)",
      sprintf("base <- %slayout_with_fr(g, weights = NA)", p),
      "center <- colMeans(base[band == top, , drop = FALSE])",
      "angle <- atan2(base[, 2] - center[2], base[, 1] - center[1])",
      "radius <- (top - band) + ifelse(band == top & sum(band == top) > 1, 0.6, 0)",
      "for (b in unique(band)) {",
      "  on_ring <- which(band == b)",
      "  if (length(on_ring) < 2) next",
      "  ordered <- on_ring[order(angle[on_ring])]",
      "  angle[ordered] <- angle[ordered[1]] +",
      "    2 * pi * (seq_along(ordered) - 1) / length(ordered)",
      "}",
      "xy <- cbind(radius * cos(angle), radius * sin(angle))"),
    backbone = c(
      "# The backbone needs the oaqc package: install.packages(\"oaqc\").",
      "xy <- graphlayouts::layout_as_backbone(g, keep = 0.4)$xy"),
    circle = sprintf("xy <- %slayout_in_circle(g, order = order(%sV(g)$group, -%sdegree(g)))", p, p, p),
    tree = c(
      "# One root per piece of the network, its most central person.",
      sprintf("pieces <- %scomponents(g)", p),
      sprintf("reach <- %sharmonic_centrality(g, weights = NA)", p),
      "roots <- vapply(seq_len(pieces$no), function(k) {",
      "  members <- which(pieces$membership == k)",
      "  members[which.max(reach[members])]",
      "}, numeric(1))",
      sprintf("xy <- %slayout_as_tree(g, root = roots)", p)),
    layers = c(
      "# Layers follow the direction of the ties, so the directed copy is used.",
      sprintf("layers <- %slayout_with_sugiyama(gd)$layout", p),
      sprintf("xy <- layers[match(%sV(g)$name, %sV(gd)$name), , drop = FALSE]", p, p)),
    sprintf("xy <- %slayout_with_fr(g)", p))
  label <- LAYOUTS$label[LAYOUTS$key == key]
  c(sprintf("# The layout shown in the app: %s.", label), "set.seed(42)", body)
}

export_script <- function(method = "louvain", size_by = "degree",
                          dialect = c("igraph", "tidy"),
                          palette = "standard", color_by = "detected",
                          removed = character(0), directed = FALSE,
                          layout = "force") {
  dialect <- match.arg(dialect)
  # The method name is written into code a reader is told to run, and it
  # arrives from the page, which can send anything. Only a method this
  # app offers is written; anything else becomes the default.
  if (!isTRUE(method %in% community_methods())) method <- "louvain"
  # The sizing choice also arrives from the page. Only the two measures
  # the map offers are recognized, and anything else sizes by degree.
  measure <- if (identical(size_by, "between")) "betweenness" else "degree"
  # igraph's Leiden defaults to the constant Potts model, which neither
  # matches the app's groups nor records a modularity, so the script
  # asks for modularity the way the app does.
  extra <- if (method == "leiden") ", objective_function = \"modularity\"" else ""
  # A people file property is named by the coloring key, which the app
  # prefixes so a column cannot collide with its built in views. The
  # prefix is removed and the remaining name is written through
  # r_string, since a column name is the reader's own text.
  property <- if (is.character(color_by) && length(color_by) == 1 &&
                  startsWith(color_by, "attr:")) {
    sub("^attr:", "", color_by)
  } else {
    NULL
  }
  # The removed set is names, as the app keeps it. Missing values and
  # repeats are dropped so the script's list reads the way the panel
  # beside the map does.
  removed <- if (is.character(removed)) unique(removed[!is.na(removed)]) else character(0)
  views <- script_views(color_by)
  # The layout key also arrives from the page. Only a layout this app
  # offers is written, and layers only when the ties have a direction,
  # since it needs the directed copy; anything else is the force layout.
  if (!isTRUE(layout %in% LAYOUTS$key) ||
      (identical(layout, "layers") && !isTRUE(directed))) {
    layout <- "force"
  }
  needs_graphlayouts <- layout %in% c("stress", "backbone")

  if (dialect == "igraph") {
    # One drawing line per view. The property and What if views are
    # wrapped in a check, so a script run without a people file or with
    # no one taken out skips those maps instead of stopping.
    draws <- vapply(views, function(v) {
      if (v[1] == "attribute") {
        sprintf("if (!is.null(people)) draw_map(V(g)$attribute, %s)", v[2])
      } else if (v[1] == "status") {
        sprintf("if (length(removed) > 0) {\n  draw_map(V(g)$status, %s%s)\n}", v[2], v[3])
      } else {
        sprintf("draw_map(V(g)$%s, %s%s)", v[1], v[2], v[3])
      }
    }, "")
    return(paste(c(
      "# Reproduce this analysis outside the app, the igraph way.",
      "# Requires: igraph, and cluster for the positions view, which ships",
      "# with R. Point the read.csv at your own edge list.",
      if (needs_graphlayouts) {
        c("# This layout also needs graphlayouts, which ggraph installs, or",
          "# install.packages(\"graphlayouts\") on its own.")
      },
      "",
      "library(igraph)",
      "",
      'edges <- read.csv("your_edges.csv", stringsAsFactors = FALSE)',
      "",
      "# The app reads the third column as tie strength whatever it is",
      "# called, and treats a file without one as every tie counting once.",
      "# These lines do the same, so the numbers below match the app.",
      "if (ncol(edges) >= 3) names(edges)[3] <- \"weight\"",
      "if (!\"weight\" %in% names(edges)) edges$weight <- 1",
      "# igraph::simplify is named in full because purrr, which the",
      "# tidyverse attaches, has a simplify() of its own that would",
      "# silently leave reciprocal ties as two ties instead of one.",
      "g <- igraph::simplify(graph_from_data_frame(edges, directed = FALSE))",
      "",
      script_inputs(property, removed, directed),
      "",
      script_helpers(),
      "",
      "# Per person centralities",
      "V(g)$degree      <- degree(g)",
      "# Paths count steps, not strengths. igraph would read a strength as a",
      "# distance, which makes a strong tie a long one, so weights are off.",
      "V(g)$betweenness <- betweenness(g, weights = NA, normalized = TRUE)",
      "V(g)$closeness   <- harmonic_centrality(g, weights = NA, normalized = TRUE)",
      "V(g)$eigenvector <- eigen_centrality(g)$vector",
      "V(g)$pagerank    <- page_rank(g)$vector",
      "",
      "# Community detection. Louvain and Leiden break ties at random, so",
      "# the seed is set to the one the app uses.",
      "set.seed(42)",
      sprintf("communities <- cluster_%s(g%s)", method, extra),
      "V(g)$group <- membership(communities)",
      "cat(\"Modularity:\", modularity(g, membership(communities)), \"\\n\")",
      "",
      "# Every grouping the map can be colored by, as a vertex attribute.",
      "V(g)$group_name <- as.character(group_label(V(g)$group))",
      "V(g)$core       <- ifelse(core_split(g), \"Core\", \"Periphery\")",
      "gd <- if (directed) {",
      "  igraph::simplify(graph_from_data_frame(edges[, 1:2], directed = TRUE))",
      "}",
      "V(g)$position   <- as.character(position_split(g, gd))",
      "V(g)$status     <- as.character(removal_status(g, removed))",
      "",
      script_read_people(),
      "if (!is.null(people)) {",
      "  V(g)$attribute <- people_category(people, V(g)$name, property)",
      "}",
      "",
      "# The maps. The layout is computed once and shared, so people stay in",
      "# the same place from one view to the next, as they do in the app.",
      "# Shape repeats the color's message, so a map printed in gray or read",
      "# by someone who does not see every color still separates groups.",
      script_palette(palette),
      "shapes <- c(21, 22, 23, 24, 25)",
      "# The What if view has colors of its own: the people taken out in",
      "# dark gray, the people cut off in vermillion, and everyone still",
      "# connected in light gray, so the effect of the departure stands out.",
      "status_levels <- c(\"Removed\", \"Cut off\", \"Still connected\")",
      "status_colors <- c(\"#4d4d4d\", \"#d55e00\", \"#bdbdbd\")",
      script_layout_lines(layout, "igraph"),
      "xy <- norm_coords(xy)",
      sprintf("measure <- V(g)$%s", measure),
      "size <- 1 + 1.6 * if (max(measure) > 0) measure / max(measure) else 0",
      "",
      "draw_map <- function(category, title, levels = NULL, colors = palette) {",
      "  category <- by_size(category, levels = levels)",
      "  code <- as.integer(category)",
      "  fill <- colors[(code - 1) %% length(colors) + 1]",
      "  shape <- shapes[(code - 1) %% length(shapes) + 1]",
      "  plot(g, layout = xy, rescale = FALSE, vertex.shape = \"none\",",
      "       vertex.label = NA, edge.color = adjustcolor(\"gray40\", 0.35),",
      "       edge.width = 0.6, main = title)",
      "  points(xy, pch = shape, bg = fill, col = \"white\", cex = size)",
      "  text(xy, labels = V(g)$name, pos = 3, cex = 0.55, col = \"gray20\")",
      "  key <- seq_len(nlevels(category))",
      "  legend(\"bottomleft\", legend = levels(category), bty = \"n\", cex = 0.75,",
      "         pch = shapes[(key - 1) %% length(shapes) + 1],",
      "         pt.bg = colors[(key - 1) %% length(colors) + 1])",
      "}",
      "",
      "# One map per view. The one last shown in the app is drawn last.",
      unname(draws)
    ), collapse = "\n"))
  }

  # The tidy maps are ggplot objects, which do not draw themselves when a
  # script is sourced, so each is printed explicitly. Without print() a
  # reader running source() would see the tables and no maps at all.
  draws <- vapply(views, function(v) {
    if (v[1] == "attribute") {
      sprintf("if (!is.null(people)) print(draw_map(\"attribute\", %s))", v[2])
    } else if (v[1] == "status") {
      sprintf("if (length(removed) > 0) {\n  print(draw_map(\"status\", %s%s))\n}", v[2], v[3])
    } else {
      sprintf("print(draw_map(\"%s\", %s%s))", v[1], v[2], v[3])
    }
  }, "")
  paste(c(
    "# Reproduce this analysis outside the app, the tidy way.",
    "# Requires: tidygraph, ggraph, dplyr, ggplot2, and cluster for the",
    "# positions view, which ships with R. These are the packages the app",
    "# itself uses, so the numbers below are the ones it reports rather",
    "# than a close approximation of them.",
    "",
    "library(tidygraph)",
    "library(ggraph)",
    "library(dplyr)",
    "library(ggplot2)",
    "",
    'edges <- read.csv("your_edges.csv", stringsAsFactors = FALSE)',
    "",
    "# The app reads the third column as tie strength whatever it is",
    "# called, and treats a file without one as every tie counting once.",
    "# These lines do the same, so the numbers below match the app.",
    "if (ncol(edges) >= 3) names(edges)[3] <- \"weight\"",
    "if (!\"weight\" %in% names(edges)) edges$weight <- 1",
    "",
    script_inputs(property, removed, directed),
    "",
    script_helpers(),
    "",
    "# A tbl_graph holds the nodes and the edges as two tables you can",
    "# work on with the usual verbs. activate() says which one a verb",
    "# applies to.",
    "g <- as_tbl_graph(edges, directed = FALSE) |>",
    "  convert(to_simple) |>",
    "  activate(edges) |>",
    "  mutate(weight = purrr::map_dbl(.orig_data, ~ sum(.x$weight))) |>",
    "  select(from, to, weight)",
    "",
    "# Per person centralities. Every one of these is a column, so the",
    "# result can be filtered, arranged, and joined like any other table.",
    "g <- g |>",
    "  activate(nodes) |>",
    "  mutate(",
    "    degree      = centrality_degree(),",
    "    betweenness = centrality_betweenness(normalized = TRUE),",
    "    closeness   = igraph::harmonic_centrality(.G(), weights = NA,",
    "                                          normalized = TRUE),",
    "    eigenvector = centrality_eigen(weights = weight),",
    "    pagerank    = centrality_pagerank(weights = weight)",
    "  )",
    "",
    "# Louvain and Leiden break ties at random, so the seed is set to the",
    "# one the app uses immediately before the grouping runs.",
    "set.seed(42)",
    "g <- g |>",
    "  activate(nodes) |>",
    sprintf("  mutate(group = as.factor(group_%s(weights = weight%s)))", method, extra),
    "",
    "# Every grouping the map can be colored by, as a column. .G() hands",
    "# the helpers the graph itself, in the same order as the rows.",
    "gd <- if (directed) {",
    "  igraph::simplify(igraph::graph_from_data_frame(edges[, 1:2],",
    "                                                directed = TRUE))",
    "}",
    "g <- g |>",
    "  activate(nodes) |>",
    "  mutate(",
    "    group_name = group_label(group),",
    "    core       = ifelse(core_split(.G()), \"Core\", \"Periphery\"),",
    "    position   = position_split(.G(), gd),",
    "    status     = removal_status(.G(), removed)",
    "  )",
    "",
    script_read_people(),
    "if (!is.null(people)) {",
    "  g <- g |>",
    "    activate(nodes) |>",
    "    mutate(attribute = people_category(people, name, property))",
    "}",
    "",
    "# The people table, in the order the app sorts it",
    "people_table <- g |>",
    "  activate(nodes) |>",
    "  as_tibble() |>",
    sprintf("  arrange(desc(%s))", measure),
    "print(people_table, n = 20)",
    "",
    "# How separated the groups are. Above 0.3 is usually read as a",
    "# real division rather than an artifact of the algorithm.",
    "g |>",
    "  activate(nodes) |>",
    "  mutate(modularity = graph_modularity(group = group, weights = weight)) |>",
    "  as_tibble() |>",
    "  slice(1) |>",
    "  pull(modularity)",
    "",
    "# The maps. The layout is computed once and shared, so people stay in",
    "# the same place from one view to the next, as they do in the app.",
    "# Shape repeats the color's message, so a map printed in gray or read",
    "# by someone who does not see every color still separates groups.",
    script_palette(palette),
    "shapes <- c(21, 22, 23, 24, 25)",
    "# The What if view has colors of its own: the people taken out in",
    "# dark gray, the people cut off in vermillion, and everyone still",
    "# connected in light gray, so the effect of the departure stands out.",
    "status_levels <- c(\"Removed\", \"Cut off\", \"Still connected\")",
    "status_colors <- c(\"#4d4d4d\", \"#d55e00\", \"#bdbdbd\")",
    script_layout_lines(layout, "tidy"),
    "layout <- create_layout(g, layout = \"manual\", x = xy[, 1], y = xy[, 2])",
    "",
    "draw_map <- function(column, title, levels = NULL, colors = palette) {",
    "  layout$category <- by_size(layout[[column]], levels = levels)",
    "  n <- nlevels(layout$category)",
    "  ggraph(layout) +",
    "    geom_edge_link(alpha = 0.35, width = 0.4) +",
    sprintf("    geom_node_point(aes(size = %s, fill = category, shape = category),", measure),
    "                    color = \"white\") +",
    "    geom_node_text(aes(label = name), repel = TRUE, size = 3) +",
    "    scale_fill_manual(values = rep(colors, length.out = n)) +",
    "    scale_shape_manual(values = rep(shapes, length.out = n)) +",
    "    scale_size_continuous(range = c(2, 9)) +",
    "    labs(title = title, fill = NULL, shape = NULL) +",
    "    theme_graph(base_family = \"sans\")",
    "}",
    "",
    "# One map per view. The one last shown in the app is drawn last.",
    "# Each is a ggplot, so ggsave() writes any of them to a file.",
    unname(draws)
  ), collapse = "\n")
}
