# scenarios.R
# What happens to a network when someone leaves. A reader chooses one or
# more people, and the app takes them out and measures what the rest of
# the network loses: who is cut off, how many pieces it falls into, how
# many pairs of people can no longer reach each other, and how much
# longer the routes become for those who still can.
#
# Copyright Abhik Roy. Released under the PolyForm Noncommercial
# License 1.0.0. See LICENSE.md.
#
# The ranking below is the reverse question: whose departure would cost
# the network the most. It follows Borgatti's key player work (2006),
# which separates the people who matter because so much passes through
# them from the people who matter because the network falls apart
# without them. Betweenness answers the first; fragmentation, used here,
# answers the second.

suppressPackageStartupMessages({
  library(igraph)
  library(tibble)
  library(dplyr)
})

# Borgatti's fragmentation: the share of pairs of people who cannot
# reach each other at all. It is zero for a network in one piece and one
# for a network with no ties.
fragmentation <- function(g) {
  n <- vcount(g)
  if (n < 2) return(0)
  sizes <- components(g)$csize
  1 - sum(sizes * (sizes - 1)) / (n * (n - 1))
}

# The average number of steps between people who can still reach each
# other. Unreachable pairs are left out rather than counted as infinite,
# since fragmentation already reports them.
reachable_distance <- function(g) {
  if (vcount(g) < 2 || ecount(g) == 0) return(NA_real_)
  suppressWarnings(mean_distance(g, weights = NA, unconnected = TRUE))
}

# Which people sit in the largest piece of a graph, by name.
main_piece <- function(g) {
  if (vcount(g) == 0) return(character(0))
  comp <- components(g)
  V(g)$name[comp$membership == which.max(comp$csize)]
}

# The effect of removing a set of people. Everything is measured on the
# people who remain, so a departure that takes two people with it is
# reported as two stranded people, not as four missing ones.
removal_effect <- function(metrics, removed) {
  gi <- as_plain_igraph(metrics$graph)
  removed <- intersect(removed, V(gi)$name)
  remaining <- setdiff(V(gi)$name, removed)
  after <- delete_vertices(gi, which(V(gi)$name %in% removed))

  # Stranded means in the main piece before and outside it after. A
  # person who was already off on their own has not lost anything.
  before_main <- main_piece(gi)
  after_main <- main_piece(after)
  stranded <- setdiff(intersect(before_main, remaining), after_main)

  list(
    removed = removed,
    stranded = stranded,
    ties_lost = ecount(gi) - ecount(after),
    pieces_before = components(gi)$no,
    pieces_after = if (vcount(after) > 0) components(after)$no else 0L,
    fragmentation_before = fragmentation(gi),
    fragmentation_after = fragmentation(after),
    distance_before = reachable_distance(gi),
    distance_after = reachable_distance(after),
    main_before = length(before_main),
    main_after = length(after_main)
  )
}

# The plain reading of a removal, for the panel beside the map.
describe_removal <- function(effect) {
  who <- name_list(effect$removed)
  leave <- switch(as.character(min(length(effect$removed), 3)),
                  "1" = "left", "2" = "both left", "all left")
  stranded <- length(effect$stranded)
  cut_off <- if (stranded == 0) {
    "everyone else would still be able to reach the rest of the network."
  } else if (stranded == 1) {
    paste(effect$stranded, "would lose every route to the rest of the network.")
  } else if (stranded <= 3) {
    paste0(stranded, " people, ", name_list(effect$stranded),
           ", would lose every route to the rest of the network.")
  } else {
    paste0(stranded, " people would lose every route to the rest of the ",
           "network, among them ", name_list(utils::head(effect$stranded, 3)),
           ".")
  }
  reach <- if (effect$fragmentation_after > effect$fragmentation_before + 0.005) {
    sprintf(paste("The share of pairs who can reach each other would fall",
                  "from %s to %s."),
            pct(1 - effect$fragmentation_before),
            pct(1 - effect$fragmentation_after))
  } else {
    "Every pair that could reach each other before still could."
  }
  longer <- if (is.finite(effect$distance_before) &&
                is.finite(effect$distance_after) &&
                effect$distance_after > effect$distance_before + 0.05) {
    sprintf(paste(" For those still connected, a typical route would grow",
                  "from %.1f to %.1f steps."),
            effect$distance_before, effect$distance_after)
  } else ""
  paste0("If ", who, " ", leave, ", ", cut_off, " ", reach, longer)
}

# The largest network ranked one person at a time. Each removal is a
# component count, which is cheap, but a few thousand of them on a large
# network would still hold the session for longer than a reader waits.
KEY_PLAYER_LIMIT <- 2000

# Every person ranked by what their departure alone would cost: how much
# fragmentation rises and how many people would be stranded. Ties in
# the ranking are broken by betweenness, the measure a reader is most
# likely to already be looking at.
key_player_ranking <- function(metrics) {
  gi <- as_plain_igraph(metrics$graph)
  n <- vcount(gi)
  if (n > KEY_PLAYER_LIMIT || n < 3) return(NULL)
  base <- fragmentation(gi)
  base_main <- main_piece(gi)
  rows <- lapply(seq_len(n), function(i) {
    after <- delete_vertices(gi, i)
    after_main <- main_piece(after)
    tibble(
      name = V(gi)$name[i],
      fragmentation_rise = round(fragmentation(after) - base, 4),
      people_stranded = length(setdiff(setdiff(base_main, V(gi)$name[i]),
                                       after_main)),
      ties_held = as.integer(degree(gi)[i])
    )
  })
  btw <- betweenness(gi, weights = NA)
  bind_rows(rows) |>
    mutate(betweenness = round(btw, 2)) |>
    arrange(desc(fragmentation_rise), desc(people_stranded),
            desc(betweenness), name)
}

# The few people whose departure together would fragment the network
# most, chosen greedily: the single most damaging person first, then the
# person who does the most further damage once the first is gone, and so
# on. Greedy selection is Borgatti's own suggestion for this problem; it
# finds a set that is good rather than one proven to be best, which
# would mean trying every combination.
key_player_set <- function(metrics, k = 3) {
  gi <- as_plain_igraph(metrics$graph)
  if (vcount(gi) > KEY_PLAYER_LIMIT || vcount(gi) <= k + 1) return(NULL)
  chosen <- character(0)
  for (step in seq_len(k)) {
    left <- setdiff(V(gi)$name, chosen)
    scores <- vapply(left, function(nm) {
      fragmentation(delete_vertices(gi, which(V(gi)$name %in% c(chosen, nm))))
    }, numeric(1))
    if (all(scores <= 0)) break
    chosen <- c(chosen, left[which.max(scores)])
  }
  if (length(chosen) == 0) return(NULL)
  removal_effect(metrics, chosen)
}
