# attributes.R
# What a file of people adds to a file of ties. The ties say who works
# with whom; a people file says who each person is: their team, their
# site, their role. With both, questions the ties alone cannot answer
# become answerable. Do teams keep to themselves? Do the groups the
# ties fall into match the teams on the chart? Who carries information
# between teams, and in which direction?
#
# Copyright Abhik Roy. Released under the PolyForm Noncommercial
# License 1.0.0. See LICENSE.md.
#
# The people file is a table with one row per person. Its first column
# is the name the tie list uses, and every other column is a property of
# that person. Only properties with a handful of values can group
# people, so a column holding a different value for almost everyone,
# such as an email address or an age in years, is set aside rather than
# drawn as forty groups of one.

suppressPackageStartupMessages({
  library(igraph)
  library(tibble)
  library(dplyr)
})

# The most categories one property may have and still be shown as
# groups. It matches the thirty six glyphs the map can tell apart.
ATTRIBUTE_LEVEL_CAP <- 36
NOT_RECORDED <- "Not recorded"

# Tidies a people table: names trimmed, every property read as text,
# and blank cells read as missing. Duplicate names keep their first row,
# since a person can only be on the map once.
clean_people <- function(df) {
  if (is.null(df) || !is.data.frame(df) || ncol(df) < 2) return(NULL)
  out <- data.frame(name = trimws(as.character(df[[1]])),
                    stringsAsFactors = FALSE)
  props <- names(df)[-1]
  props[!nzchar(trimws(props))] <- paste0("Column ", which(!nzchar(trimws(props))) + 1)
  for (i in seq_along(props)) {
    value <- trimws(as.character(df[[i + 1]]))
    value[!nzchar(value) | value %in% c("NA", "N/A", "na", "n/a")] <- NA
    out[[props[i]]] <- value
  }
  out <- out[nzchar(out$name) & !is.na(out$name), , drop = FALSE]
  out[!duplicated(out$name), , drop = FALSE]
}

read_people_upload <- function(path, original_name = "") {
  df <- read_table_file(path)
  people <- clean_people(df)
  if (is.null(people) || nrow(people) == 0) {
    return(list(ok = FALSE, message = paste(
      "That people file could not be read. It needs a column of names",
      "that match the tie list, then one or more columns describing",
      "each person, such as team or site.")))
  }
  list(ok = TRUE, people = people, message = NULL)
}

# The properties that can group the people on this map. A property
# qualifies when, among the people who are actually in the network, it
# takes at least two values and no more than the map can draw with one
# glyph left over for people it does not describe, and when it is not
# simply a different value for nearly everyone.
usable_attributes <- function(people, node_names) {
  if (is.null(people) || ncol(people) < 2) return(character(0))
  here <- people[people$name %in% node_names, , drop = FALSE]
  if (nrow(here) < 2) return(character(0))
  props <- setdiff(names(here), "name")
  keep <- vapply(props, function(p) {
    values <- here[[p]][!is.na(here[[p]])]
    levels <- length(unique(values))
    levels >= 2 && levels <= ATTRIBUTE_LEVEL_CAP - 1 &&
      levels < max(3, 0.8 * length(values))
  }, logical(1))
  props[keep]
}

# How many people in the network the people file describes, and who it
# missed, so the screen can say so rather than quietly coloring the
# missing people as one more category.
people_coverage <- function(people, node_names) {
  found <- node_names %in% people$name
  list(matched = sum(found), total = length(node_names),
       missing = node_names[!found])
}

# One property turned into a grouping of the network's people, in the
# order the network lists them. Categories are numbered by size, the
# largest first, so the first color and shape go to the biggest group
# just as they do for the groups found in the ties. People the file does
# not describe share a last category of their own.
attribute_codes <- function(people, node_names, prop) {
  value <- people[[prop]][match(node_names, people$name)]
  value[is.na(value)] <- NOT_RECORDED
  counts <- sort(table(value[value != NOT_RECORDED]), decreasing = TRUE)
  labels <- names(counts)
  if (any(value == NOT_RECORDED)) labels <- c(labels, NOT_RECORDED)
  codes <- match(value, labels)
  list(codes = codes, labels = labels, property = prop,
       recorded = value != NOT_RECORDED)
}

# The ties among people whose property is recorded. Ties to someone the
# file does not describe say nothing about whether groups mix, so they
# are left out of every measure here, and the screen reports how many.
recorded_subgraph <- function(gi, grouping) {
  keep <- which(grouping$recorded)
  list(graph = induced_subgraph(gi, keep), codes = grouping$codes[keep])
}

# Everything the Research tab reports about one property.
#
# The E-I index of Krackhardt and Stern (1988) is the share of ties
# between categories minus the share inside them, from minus one, every
# tie inside, to plus one, every tie between. Nominal assortativity
# (Newman 2003) asks the same question corrected for category sizes, so
# a large team does not look cliquish only because most of the network
# is in it. Agreement with the detected groups uses normalized mutual
# information and the adjusted Rand index (Hubert and Arabie 1985): one
# means the groups the ties fall into are exactly the categories, and
# zero means they are unrelated.
attribute_analysis <- function(metrics, grouping) {
  gi <- as_plain_igraph(metrics$graph)
  sub <- recorded_subgraph(gi, grouping)
  g <- sub$graph
  codes <- sub$codes
  ties <- ecount(g)
  ei <- if (ties > 0) ei_index(g, codes) else NA_real_
  assort <- if (ties > 0 && length(unique(codes)) > 1) {
    suppressWarnings(assortativity_nominal(g, types = codes,
                                           directed = FALSE))
  } else {
    NA_real_
  }

  detected <- metrics$membership[match(V(gi)$name, metrics$names)]
  recorded_detected <- detected[grouping$recorded]
  agree_nmi <- if (length(codes) > 1) {
    suppressWarnings(igraph::compare(codes, recorded_detected, method = "nmi"))
  } else NA_real_
  agree_ari <- if (length(codes) > 1) {
    suppressWarnings(igraph::compare(codes, recorded_detected,
                                     method = "adjusted.rand"))
  } else NA_real_

  pairs <- if (ties > 0) ends(g, E(g), names = FALSE) else matrix(0L, 0, 2)
  a <- codes[pairs[, 1]]
  b <- codes[pairs[, 2]]
  labels <- grouping$labels
  per_category <- lapply(seq_along(labels), function(k) {
    if (labels[k] == NOT_RECORDED) return(NULL)
    inside <- sum(a == k & b == k)
    outside <- sum(xor(a == k, b == k))
    tibble(category = labels[k],
           people = sum(grouping$codes == k),
           ties_inside = inside,
           ties_to_others = outside,
           ei = if (inside + outside > 0) {
             (outside - inside) / (inside + outside)
           } else NA_real_)
  })
  per_category <- bind_rows(per_category)

  # Who is tied to whom, by category, counting each tie once. The pair
  # is written in category order so a tie from Design to Sales and one
  # from Sales to Design land in the same row.
  mixing <- if (ties > 0) {
    lo <- pmin(a, b); hi <- pmax(a, b)
    tibble(first = labels[lo], second = labels[hi]) |>
      count(first, second, name = "ties") |>
      arrange(desc(ties))
  } else {
    tibble(first = character(0), second = character(0), ties = integer(0))
  }

  list(property = grouping$property, ei = ei, assortativity = assort,
       nmi = agree_nmi, ari = agree_ari, per_category = per_category,
       mixing = mixing, ties_used = ties,
       ties_left_out = ecount(gi) - ties,
       people_left_out = sum(!grouping$recorded))
}

# The largest network brokerage roles are counted for. Counting walks
# every two step path, which grows with the square of how many ties the
# busiest people hold, and past this size it would hold the session.
BROKERAGE_LIMIT <- 3000

# Brokerage roles, after Gould and Fernandez (1989). A broker is the
# middle person on a two step path whose ends are not tied to each
# other, so the middle person is the only link between them on that
# path. What kind of broker depends on which of the three share a
# category.
#
# Coordinator: all three in the same category. Consultant (itinerant in
# the original): the two ends share a category the broker is outside of.
# Representative: the broker shares a category with the sender and
# passes something out to another category. Gatekeeper: the broker
# shares a category with the receiver and lets something in from
# outside. Liaison: all three in different categories.
#
# Representative and gatekeeper differ only by direction. On a network
# without direction they cannot be told apart, so they are counted
# together and the screen says so.
brokerage_roles <- function(metrics, grouping) {
  gi <- as_plain_igraph(metrics$graph)
  gd <- metrics$digraph
  directed <- !is.null(gd)
  g <- if (directed) as_plain_igraph(gd) else gi
  n <- vcount(g)
  if (n > BROKERAGE_LIMIT) return(NULL)

  codes <- grouping$codes[match(V(g)$name, V(gi)$name)]
  recorded <- grouping$recorded[match(V(g)$name, V(gi)$name)]
  codes[!recorded | is.na(codes)] <- NA

  adj <- as_adjacency_matrix(g, sparse = FALSE) != 0
  if (!directed) adj <- adj | t(adj)
  roles <- matrix(0L, n, 5, dimnames = list(NULL, c(
    "coordinator", "consultant", "representative", "gatekeeper", "liaison")))

  for (b in seq_len(n)) {
    gb <- codes[b]
    if (is.na(gb)) next
    senders <- which(adj[, b])
    receivers <- which(adj[b, ])
    if (length(senders) == 0 || length(receivers) == 0) next
    grid <- expand.grid(a = senders, c = receivers)
    grid <- grid[grid$a != grid$c, , drop = FALSE]
    if (!directed) grid <- grid[grid$a < grid$c, , drop = FALSE]
    if (nrow(grid) == 0) next
    # The ends must not be tied to each other in the direction the path
    # runs, or the middle person is not needed to connect them.
    open <- !adj[cbind(grid$a, grid$c)]
    grid <- grid[open, , drop = FALSE]
    ga <- codes[grid$a]
    gc <- codes[grid$c]
    ok <- !is.na(ga) & !is.na(gc)
    ga <- ga[ok]; gc <- gc[ok]
    if (length(ga) == 0) next
    roles[b, "coordinator"] <- sum(ga == gb & gc == gb)
    roles[b, "consultant"] <- sum(ga == gc & ga != gb)
    roles[b, "representative"] <- sum(ga == gb & gc != gb)
    roles[b, "gatekeeper"] <- sum(gc == gb & ga != gb)
    roles[b, "liaison"] <- sum(ga != gb & gc != gb & ga != gc)
  }

  out <- tibble(name = V(g)$name,
                category = ifelse(is.na(codes), NOT_RECORDED,
                                  grouping$labels[pmax(1L, codes)]),
                as_tibble(roles))
  if (!directed) {
    out <- out |>
      mutate(representative_or_gatekeeper = representative + gatekeeper) |>
      select(-representative, -gatekeeper) |>
      relocate(representative_or_gatekeeper, .before = liaison)
  }
  out |>
    mutate(total = rowSums(across(where(is.numeric)))) |>
    arrange(desc(total), name) |>
    structure(directed = directed)
}

# Plain names and one line definitions for each role, in the order the
# table shows them, for the column headings and the Help screen.
brokerage_role_labels <- function(directed) {
  base <- c(
    coordinator = "Coordinator",
    consultant = "Consultant",
    representative = "Representative",
    gatekeeper = "Gatekeeper",
    representative_or_gatekeeper = "Representative or gatekeeper",
    liaison = "Liaison")
  keep <- if (directed) {
    c("coordinator", "consultant", "representative", "gatekeeper", "liaison")
  } else {
    c("coordinator", "consultant", "representative_or_gatekeeper", "liaison")
  }
  base[keep]
}

# A sentence about one property, for the reading panel. It says how
# much the categories keep to themselves and how closely the groups
# found in the ties follow them, which are the two things a person
# loading a team list usually wants to know first.
describe_attribute <- function(analysis) {
  prop <- analysis$property
  if (!is.finite(analysis$ei)) {
    return(paste("Too few ties join people whose", prop, "is recorded",
                 "to say anything about how the categories mix."))
  }
  inside_share <- (1 - analysis$ei) / 2
  mixing <- if (analysis$ei < -0.5) {
    "keep almost entirely to their own"
  } else if (analysis$ei < -0.1) {
    "lean toward their own"
  } else if (analysis$ei <= 0.1) {
    "split their ties about evenly between their own and others"
  } else {
    "reach outside their own more than they stay inside it"
  }
  agree <- analysis$ari
  match_text <- if (!is.finite(agree)) {
    ""
  } else if (agree > 0.6) {
    paste0(" The groups found in the ties follow ", prop,
           " closely, so the map's groups are largely the ", prop,
           " categories.")
  } else if (agree > 0.2) {
    paste0(" The groups found in the ties follow ", prop,
           " in part, so some groups cut across it.")
  } else {
    paste0(" The groups found in the ties do not follow ", prop,
           ", so the ties are organized by something else.")
  }
  paste0("By ", prop, ", people ", mixing, ". ",
         round(100 * inside_share), " percent of ties stay inside one ",
         "category.", match_text)
}
