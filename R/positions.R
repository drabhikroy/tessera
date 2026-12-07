# positions.R
# Two ways of sorting people by where they sit rather than by who they
# cluster with. Groups found in the ties answer "who works together";
# these answer "who is central to the whole" and "who plays the same
# part".
#
# Copyright Abhik Roy. Released under the PolyForm Noncommercial
# License 1.0.0. See LICENSE.md.
#
# Core and periphery follows Borgatti and Everett (1999). The ideal is a
# core whose members are all tied to each other and a periphery whose
# members are not tied to each other at all; ties between the two are
# left out of the comparison, which is the version of the model most
# often used because it makes no claim about how the core treats the
# periphery. The fit is the correlation between the network and that
# ideal, so a fit near one means the pattern describes the network well
# and a fit near zero means the network has no core worth naming.
#
# Positions follow the structural equivalence tradition (Lorrain and
# White 1971, Burt 1976). Two people are equivalent when they are tied
# to the same others, whether or not they are tied to each other. Each
# person's row of ties is correlated with everyone else's, the people
# are clustered on those correlations, and the number of positions is
# the one with the clearest separation by average silhouette
# (Rousseeuw 1987). Two account managers who never speak can share a
# position because they deal with the same people, which is exactly
# what the group view cannot show.

suppressPackageStartupMessages({
  library(igraph)
  library(tibble)
  library(dplyr)
})

# Both methods compare every pair of people, so both grow with the
# square of the network. Past this size they would hold the session.
POSITION_LIMIT <- 1000

# The correlation between the network and the ideal pattern, from
# counts alone. Over the cells the model compares (ordered pairs inside
# the core and inside the periphery), the network is a run of ones and
# zeros and so is the ideal, and Pearson's correlation between two such
# runs needs only how many cells there are, how many ties the network
# has there, how many the ideal has, and how many they share. The ideal
# has a tie in every core cell and the network's ties in core cells are
# exactly the shared ones, so core ties and periphery ties are enough.
core_fit_counts <- function(n, k, core_ties, peri_ties) {
  cells <- k * (k - 1) + (n - k) * (n - k - 1)
  ideal <- k * (k - 1)
  observed <- core_ties + peri_ties
  spread <- observed * (cells - observed) * ideal * (cells - ideal)
  if (!is.finite(spread) || spread <= 0) return(NA_real_)
  (cells * core_ties - observed * ideal) / sqrt(spread)
}

# The search. People are ordered by degree and every cut point is tried,
# so the first guess is the best core made of the best connected
# people. Single moves across the boundary are then tried until none
# improves the fit, which catches the person whose ties are many but go
# to the wrong people. This is a local search, so it finds a good split
# rather than proving it is the best one.
#
# Both steps are done with counts rather than by rebuilding the
# comparison for every trial. Running sums over the reordered matrix
# give every cut point at once, and moving one person changes the core
# and periphery tie counts by twice that person's ties to each side, so
# a full pass of moves costs no more than reading the matrix once.
core_periphery <- function(metrics) {
  gi <- as_plain_igraph(metrics$graph)
  n <- vcount(gi)
  if (n < 4 || n > POSITION_LIMIT || ecount(gi) == 0) return(NULL)
  adj <- as_adjacency_matrix(gi, sparse = FALSE) != 0
  adj <- (adj | t(adj)) * 1
  diag(adj) <- 0
  ord <- order(-rowSums(adj), V(gi)$name)
  sums <- apply(apply(adj[ord, ord], 2, cumsum), 1, cumsum)
  sums <- t(sums)
  total <- sums[n, n]
  fits <- vapply(2:(n - 2), function(k) {
    core_ties <- sums[k, k]
    peri_ties <- total - 2 * sums[k, n] + sums[k, k]
    f <- core_fit_counts(n, k, core_ties, peri_ties)
    if (is.finite(f)) f else -Inf
  }, numeric(1))
  if (all(!is.finite(fits))) return(NULL)
  k <- which.max(fits) + 1
  in_core <- seq_len(n) %in% ord[seq_len(k)]
  best <- max(fits)

  to_core <- as.vector(adj %*% in_core)
  to_peri <- rowSums(adj) - to_core
  core_ties <- sum(adj[in_core, in_core])
  peri_ties <- sum(adj[!in_core, !in_core])
  improved <- TRUE
  rounds <- 0
  while (improved && rounds < 50) {
    improved <- FALSE
    rounds <- rounds + 1
    for (v in seq_len(n)) {
      joining <- !in_core[v]
      k_new <- if (joining) k + 1 else k - 1
      if (k_new < 2 || k_new > n - 2) next
      c_new <- core_ties + if (joining) 2 * to_core[v] else -2 * to_core[v]
      p_new <- peri_ties + if (joining) -2 * to_peri[v] else 2 * to_peri[v]
      f <- core_fit_counts(n, k_new, c_new, p_new)
      if (is.finite(f) && f > best + 1e-9) {
        in_core[v] <- joining
        k <- k_new; core_ties <- c_new; peri_ties <- p_new; best <- f
        step <- if (joining) adj[, v] else -adj[, v]
        to_core <- to_core + step
        to_peri <- to_peri - step
        improved <- TRUE
      }
    }
  }

  block_density <- function(a, b) {
    cells <- adj[a, b, drop = FALSE]
    if (identical(a, b)) {
      m <- sum(a)
      if (m < 2) return(NA_real_)
      return(sum(cells) / (m * (m - 1)))
    }
    if (sum(a) == 0 || sum(b) == 0) return(NA_real_)
    mean(cells)
  }
  list(
    fit = best,
    core = V(gi)$name[in_core],
    periphery = V(gi)$name[!in_core],
    in_core = in_core,
    density_core = block_density(in_core, in_core),
    density_between = block_density(in_core, !in_core),
    density_periphery = block_density(!in_core, !in_core)
  )
}

finite_or <- function(x, fallback) {
  if (is.null(x) || length(x) != 1 || !is.finite(x)) fallback else x
}

describe_core <- function(cp) {
  if (is.null(cp)) return("The network is too small or too large to look for a core.")
  strength <- if (cp$fit >= 0.6) {
    "a clear core and periphery"
  } else if (cp$fit >= 0.3) {
    "a loose core and periphery"
  } else {
    "little in the way of a core"
  }
  paste0("This network has ", strength, " (fit ", sprintf("%.2f", cp$fit),
         "). The core holds ", length(cp$core), " people who are tied to ",
         pct(cp$density_core), " of each other, while people on the ",
         "periphery are tied to ", pct(finite_or(cp$density_periphery, 0)),
         " of each other and to ", pct(finite_or(cp$density_between, 0)),
         " of the core.")
}

# Structural equivalence positions.
equivalence_positions <- function(metrics, max_positions = 8) {
  gi <- as_plain_igraph(metrics$graph)
  gd <- metrics$digraph
  n <- vcount(gi)
  if (n < 6 || n > POSITION_LIMIT || ecount(gi) == 0) return(NULL)
  # With direction, a person's profile is who they send to and who they
  # receive from, side by side, so a person everyone asks and a person
  # who asks everyone do not land together.
  profile <- if (!is.null(gd)) {
    a <- as_adjacency_matrix(as_plain_igraph(gd), sparse = FALSE)
    a <- a[match(V(gi)$name, rownames(a)), match(V(gi)$name, colnames(a))]
    cbind(a, t(a))
  } else {
    as_adjacency_matrix(gi, sparse = FALSE)
  }
  profile <- (profile != 0) * 1
  # Someone with no variation in their row (tied to everyone or to no
  # one) has no correlation with anyone, so a tiny jitter keyed to their
  # position keeps the arithmetic defined without moving them closer to
  # anyone in particular.
  flat <- apply(profile, 1, stats::sd) == 0
  if (any(flat)) {
    profile[flat, 1] <- profile[flat, 1] + 1e-6 * seq_len(sum(flat))
  }
  similarity <- suppressWarnings(stats::cor(t(profile)))
  similarity[!is.finite(similarity)] <- 0
  distance <- stats::as.dist(1 - similarity)
  tree <- stats::hclust(distance, method = "average")

  top <- min(max_positions, floor(n / 3))
  if (top < 2) return(NULL)
  widths <- vapply(2:top, function(k) {
    cut <- stats::cutree(tree, k = k)
    if (length(unique(cut)) < 2) return(-Inf)
    sil <- cluster::silhouette(cut, distance)
    mean(sil[, "sil_width"])
  }, numeric(1))
  k <- which.max(widths) + 1
  raw <- stats::cutree(tree, k = k)

  # Positions are numbered by size, the largest first, like every other
  # grouping on the map.
  sizes <- sort(table(raw), decreasing = TRUE)
  codes <- match(raw, as.integer(names(sizes)))
  adj <- as_adjacency_matrix(gi, sparse = FALSE) != 0
  image <- outer(seq_len(k), seq_len(k), Vectorize(function(a, b) {
    rows <- codes == a; cols <- codes == b
    cells <- adj[rows, cols, drop = FALSE]
    if (a == b) {
      m <- sum(rows)
      if (m < 2) return(NA_real_)
      sum(cells) / (m * (m - 1))
    } else {
      mean(cells)
    }
  }))
  list(codes = codes, k = k, silhouette = max(widths),
       labels = paste("Position", seq_len(k)),
       members = lapply(seq_len(k), function(p) V(gi)$name[codes == p]),
       image = image, density = edge_density(gi))
}

# The image matrix as a table: one row per position, one column per
# position, each cell the share of possible ties present. A cell well
# above the network's overall density is a block of ties, which is what
# the blockmodel tradition reads as a relation between positions.
position_image_table <- function(pos) {
  tbl <- as.data.frame(round(pos$image, 2))
  names(tbl) <- pos$labels
  tibble(position = pos$labels,
         people = lengths(pos$members),
         tbl)
}

describe_positions <- function(pos) {
  if (is.null(pos)) return("The network is too small or too large to sort into positions.")
  dense <- which(pos$image > 2 * pos$density & is.finite(pos$image), arr.ind = TRUE)
  within <- sum(dense[, 1] == dense[, 2])
  across <- sum(dense[, 1] < dense[, 2])
  paste0("People fall into ", pos$k, " positions by whom they are tied ",
         "to (separation ", sprintf("%.2f", pos$silhouette), "). ",
         if (within + across == 0) {
           "No position is tied to itself or to another much more than the network as a whole."
         } else {
           paste0(
             if (within == 0) "No position is" else if (within == 1) "1 position is"
             else paste(within, "positions are"),
             " tied mostly among themselves, and ",
             if (across == 0) "no pair of positions is" else if (across == 1)
               "1 pair of positions is" else paste(across, "pairs of positions are"),
             " tied to each other more than the network as a whole.")
         })
}
