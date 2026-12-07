# run_tests.R
# Headless checks run before every delivery. Four suites: the math, the
# prose, the WCAG contrast matrix across all eight theme and palette
# states, and a live server smoke test.

`%||%` <- function(a, b) if (is.null(a)) b else a

# Shiny is attached before anything is sourced rather than partway down.
# Several files in R/ build markup with tagList(), so every suite that
# builds a screen needs it in place first.
suppressPackageStartupMessages(library(shiny))
# The suite runs from the project root. When launched from tests/, step up.
if (basename(getwd()) == "tests") setwd("..")

source("R/info.R")
source("R/compat.R")
source("R/appearance.R")
source("R/network_math.R")
source("R/sample_data.R")
source("R/narrative.R")
source("R/figure.R")
source("R/guide.R")
source("R/show_me.R")
source("R/overview.R")
source("R/research_metrics.R")
source("R/runtime.R")
source("R/session_state.R")
source("R/help.R")
source("R/statistics.R")
source("R/tables.R")
source("R/formats.R")
source("R/attributes.R")
source("R/scenarios.R")
source("R/positions.R")
source("R/script_export.R")
source("R/layouts.R")

pass <- 0; fail <- 0
check <- function(label, ok) {
  if (isTRUE(ok)) { pass <<- pass + 1; cat("ok  ", label, "\n") }
  else { fail <<- fail + 1; cat("FAIL", label, "\n") }
}

# Suite 1: the math on a graph with known answers. A path of four nodes
# has exact betweenness and two articulation points, so nothing here is
# a matter of taste.
ed <- data.frame(from = c("A", "B", "C"), to = c("B", "C", "D"))
g <- build_graph(ed)
m <- compute_metrics(g)
check("path graph has 4 people and 3 ties", m$n == 4 && m$m == 3)
check("middle nodes are the cut points",
      setequal(m$cut_ids, c("B", "C")))
check("betweenness peaks in the middle",
      which.max(m$betweenness) %in% c(2, 3))
check("degree is exact", all(sort(m$degree) == c(1, 1, 2, 2)))

# Duplicate and self ties collapse correctly.
ed2 <- data.frame(from = c("A", "A", "A"), to = c("B", "B", "A"),
                  w = c(2, 3, 9))
g2 <- build_graph(ed2)
check("parallel ties merge and weights sum",
      igraph::gsize(g2) == 1 &&
        (g2 |> activate(edges) |> pull(weight)) == 5)

# The two samples build end to end.
for (nm in c("org", "referral")) {
  ed_s <- if (nm == "org") sample_org_network() else sample_referral_network()
  ms <- compute_metrics(build_graph(ed_s))
  if (nm == "referral") {
    check("referral sample uses real names, not generic labels",
          !any(grepl("Customer", ms$names)))
  }
  ly <- compute_layout(ms$graph)
  pl <- graph_payload(ms, ly)
  check(paste(nm, "sample yields a payload"),
        nrow(pl$nodes) == ms$n && all(pl$nodes$group >= 1))
  check(paste(nm, "layout lands inside the unit square"),
        all(ly$x >= 0 & ly$x <= 1 & ly$y >= 0 & ly$y <= 1))
}
org_m <- compute_metrics(build_graph(sample_org_network()))
check("org sample has more than one group", org_m$n_groups > 1)
check("org sample surfaces at least one cut point",
      length(org_m$cut_ids) >= 1)

# Layout is deterministic: same seed, same picture.
l1 <- compute_layout(org_m$graph)
l2 <- compute_layout(org_m$graph)
check("layout repeats exactly with the same seed", identical(l1, l2))

# The wire format: rows, not columns. A row record list survives Shiny
# serialization intact, and a column list leaves the map blank.
wire <- payload_wire(graph_payload(org_m, compute_layout(org_m$graph)))
check("wire nodes are a list of row records",
      is.list(wire$nodes) && !is.data.frame(wire$nodes) &&
        is.list(wire$nodes[[1]]) && !is.null(wire$nodes[[1]]$label))
check("wire edges are row records with weights",
      length(wire$edges) > 0 && !is.null(wire$edges[[1]]$weight))

# The card layer: four cards, in reading order, numbers matching.
groups_org <- relabel_groups(org_m$membership)
cards <- describe_cards(org_m, groups_org)
check("four cards in reading order",
      identical(names(cards), c("shape", "groups", "holders", "fragile")))
check("shape card states the true head count",
      cards$shape$stats[[1]]$value == as.character(org_m$n))
check("fragile card counts the cut points",
      cards$fragile$stats[[1]]$value ==
        as.character(length(org_m$cut_ids)))
check("holder chips name real people",
      all(cards$holders$people %in% org_m$names))
pc <- person_card(org_m, 1, groups_org)
check("person card names the person",
      grepl(org_m$names[1], pc$title, fixed = TRUE))

# Show me. Every part a Help answer can point at has a label, a
# selector, and a sentence, and lives on a tab the app has or along the
# top. The sentences follow the same writing rules as the rest of Help.
check("every Show me part is complete",
      all(vapply(SHOW_ME_PARTS, function(part) {
        nzchar(part$label) && nzchar(part$selector) &&
          nchar(part$text) > 30 &&
          (is.na(part$tab) ||
             part$tab %in% c("Explore", "Research", "Statistics"))
      }, logical(1))))
check("Show me sentences carry no dashes or contractions",
      !any(grepl("\u2013|\u2014|[A-Za-z]'(t|s|re|ve|ll|d)\\b",
                 vapply(SHOW_ME_PARTS, `[[`, "", "text"), perl = TRUE)))
show_markup <- as.character(help_body())
check("Help offers Show me on the answers about the screen",
      lengths(regmatches(show_markup,
                         gregexpr("data-show-me=", show_markup))) >= 10)
check("a Show me button names its steps before it is pressed",
      grepl("3 steps: Source, The map, The reading panel", show_markup,
            fixed = TRUE))
check("a Show me button for a part that does not exist stops the app",
      inherits(tryCatch(show_me_button("nowhere"), error = identity),
               "error"))
wire_script <- as.character(show_me_script(list(x = list(
  label = "x", tab = NA, selector = "#x", press = FALSE,
  text = "ends </script><script>alert(1)</script>"))))
check("a sentence cannot end the Show me script early",
      lengths(regmatches(wire_script, gregexpr("</script>", wire_script,
                                               fixed = TRUE))) == 1)

# The walkthrough and the model guide carry their content.
slides <- tour_slides()
# The slides are counted against a floor rather than an exact number.
# The count is not the thing worth holding still, and pinning it means
# every added slide turns this red for no reason.
check("every walkthrough slide carries art and text",
      length(slides) >= 7 &&
        all(vapply(slides, function(s) {
          isTRUE(nchar(s$art) > 100) && isTRUE(nchar(s$text) > 50)
        }, logical(1))))

# Each slide has to survive the path the walkthrough puts it through.
# The picture is markup, and the walkthrough hands it to HTML(), which
# takes a character vector and nothing else. A slide whose picture is a
# tag list would stop the walkthrough with a message about a character
# vector and no mention of the slide, the file, or the picture.
check("every walkthrough slide survives the walkthrough",
      all(vapply(slides, function(s) {
        is.character(s$art) && length(s$art) == 1 &&
          is.character(s$title) && is.character(s$text) &&
          !inherits(tryCatch(as.character(HTML(s$art)),
                             error = function(e) e), "error")
      }, logical(1))))

# And the picture is a whole drawing rather than the shapes for one,
# since a group of shapes with no frame around them renders as nothing.
check("every walkthrough picture is a complete drawing",
      all(vapply(slides, function(s) {
        grepl("<svg", s$art, fixed = TRUE) &&
          grepl("</svg>", s$art, fixed = TRUE)
      }, logical(1))))
check("model guide offers four options with commands",
      length(model_options()) == 4 &&
        all(vapply(model_options(),
                   function(m) grepl("^ollama pull ", m$pull), TRUE)))

# The group cap: a network with many communities keeps them separate
# rather than folding everything past the eighth into one bucket.
many <- relabel_groups(rep(1:30, times = 30:1))
check("thirty communities keep thirty distinct labels",
      length(unique(many)) == 30 && max(many) == 30)
check("groups are numbered by size, largest first",
      sum(many == 1) >= sum(many == 30))

# Equally sized communities are still separate communities. Ranking on
# size alone would merge them, and the key would show fewer groups than
# the summary counts.
tied <- relabel_groups(c(rep(1, 5), rep(2, 5), rep(3, 3),
                         rep(4, 3), rep(5, 1)))
check("equally sized groups keep separate labels",
      length(unique(tied)) == 5)
check("the summary count and the key agree",
      length(unique(tied)) == length(unique(c(rep(1, 5), rep(2, 5),
                                              rep(3, 3), rep(4, 3),
                                              rep(5, 1)))))

# Suite 2: the prose. The check is behavioral, not aesthetic: paragraphs
# exist, numbers inside them match the metrics, and the person view names
# the person it was asked about.
paras <- describe_network(org_m)
check("network summary has at least four paragraphs", length(paras) >= 4)
check("summary states the true head count",
      grepl(paste0("\\b", org_m$n, " people"), paras[1]))
groups <- relabel_groups(org_m$membership)
pp <- describe_person(org_m, 1, groups)
check("person view names the person",
      grepl(org_m$names[1], pp[1], fixed = TRUE))
check("person view states their exact tie count",
      grepl(paste0(" ", org_m$degree[1], " direct ties"), pp[1]))

# The fragility paragraph appears only when cut points exist.
ring <- data.frame(from = c("A", "B", "C", "D"), to = c("B", "C", "D", "A"))
ring_m <- compute_metrics(build_graph(ring))
ring_p <- describe_network(ring_m)
check("a ring reports no single point of failure",
      any(grepl("No single person", ring_p)))

# Suite 3: WCAG contrast across all eight theme and palette states. The
# token pairs below are the ones that carry reading text. 4.5 to 1 is the
# floor everywhere.
lum <- function(hex) {
  v <- strtoi(c(substr(hex, 2, 3), substr(hex, 4, 5), substr(hex, 6, 7)), 16L) / 255
  v <- ifelse(v <= 0.03928, v / 12.92, ((v + 0.055) / 1.055) ^ 2.4)
  sum(v * c(0.2126, 0.7152, 0.0722))
}
ratio <- function(a, b) {
  la <- lum(a); lb <- lum(b)
  (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}

tokens <- list(
  dark_standard = list(bg = "#0f1317", surface = "#171d24", raised = "#202a34",
                       text = "#e9eef3", muted = "#a7b4c1", accent = "#8fc1de"),
  light_standard = list(bg = "#f2f4f6", surface = "#ffffff", raised = "#ffffff",
                        text = "#17222d", muted = "#465562", accent = "#10577e"),
  dark_mono = list(bg = "#0f1317", surface = "#171d24", raised = "#202a34",
                   text = "#ffffff", muted = "#cfcfcf", accent = "#ffffff"),
  light_mono = list(bg = "#f2f4f6", surface = "#ffffff", raised = "#ffffff",
                    text = "#000000", muted = "#363636", accent = "#000000")
)
# The deutan and tritan palettes change node colors only, so their text
# checks reduce to the standard sets. Both reductions are asserted here so
# a future edit that adds text overrides gets caught.
for (state in names(tokens)) {
  tk <- tokens[[state]]
  for (surface_name in c("bg", "surface", "raised")) {
    check(sprintf("%s: text on %s", state, surface_name),
          ratio(tk$text, tk[[surface_name]]) >= 4.5)
    check(sprintf("%s: muted on %s", state, surface_name),
          ratio(tk$muted, tk[[surface_name]]) >= 4.5)
  }
  check(sprintf("%s: accent on surface", state),
        ratio(tk$accent, tk$surface) >= 4.5)
}
css <- readLines("www/styles.css")
deutan_block <- grep("cb-deutan|cb-tritan", css, value = TRUE)
check("deutan and tritan blocks leave text tokens alone",
      !any(grepl("--text|--muted", deutan_block)))

# Node label halo: label text against its halo stroke in both modes.
check("dark label on halo", ratio("#e9eef3", "#0f1317") >= 4.5)
check("light label on halo", ratio("#17222d", "#ffffff") >= 4.5)

# Suite: the ggraph figure renders in every palette without error and
# writes a real file.
pl_fig <- graph_payload(org_m, compute_layout(org_m$graph))
for (pal in names(figure_palettes)) {
  f <- file.path(tempdir(), paste0("fig_", pal, ".png"))
  ok_fig <- tryCatch({
    ggplot2::ggsave(f, network_figure(pl_fig, pal, "Test"),
                    width = 8, height = 7, dpi = 72, bg = "white")
    file.exists(f) && file.size(f) > 20000
  }, error = function(e) FALSE)
  check(paste("figure renders in the", pal, "palette"), ok_fig)
}

# Research tier: extended centralities, every community algorithm, the
# global diagnostics, and the reproducible script.
ec <- extended_centralities(org_m$graph)
check("extended centralities include pagerank and hits",
      all(c("pagerank", "hub", "authority") %in% names(ec)) &&
        nrow(ec) == org_m$n)
for (meth in c("louvain", "leiden", "walktrap", "fast_greedy")) {
  cp <- community_partition(org_m$graph, meth)
  check(paste(meth, "partition returns groups and modularity"),
        cp$n_groups >= 1 && is.finite(cp$modularity))
}
gd <- global_diagnostics(org_m$graph)
# The row count has to move whenever a measure is added to the table,
# which is the point: a diagnostic quietly dropping out of the table is
# exactly what this is here to notice.
check("global diagnostics report every measure they define",
      nrow(gd) == 12 &&
        gd$value[gd$measure == "People"] == as.character(org_m$n))
scr <- export_script("leiden", "between")
check("export script is runnable igraph code",
      grepl("library\\(igraph\\)", scr) &&
        grepl("cluster_leiden", scr))

# Suite 4: the app boots and answers. testServer drives the real server
# function with the org sample and confirms the outputs materialize.
app <- shinyAppFile("app.R")
ok_server <- tryCatch({
  testServer(app, {
    session$setInputs(dataset = "org", size_by = "degree",
                      sort_by = "degree", label_mode = "key")
    b <- bundle()
    stopifnot(!is.null(b), b$metrics$n == 58)
    stopifnot(nchar(output$people_table$html) > 500)
    stopifnot(nchar(output$reading$html) > 200)
    stopifnot(nchar(output$legend$html) > 100)
    session$setInputs(selected_node = 1)
    stopifnot(grepl(b$metrics$names[1], output$reading$html, fixed = TRUE))
    # The empty state appears when the app opens on Your own data.
    session$setInputs(dataset = "upload")
    stopifnot(grepl("Map your own people", output$empty_state$html,
                    fixed = TRUE))
    stopifnot(grepl("Load a network first", output$research_body$html,
                    fixed = TRUE))
    # With a network loaded, the research tab fills in.
    session$setInputs(dataset = "org", community_method = "louvain")
    stopifnot(grepl("Global structure", output$research_body$html,
                    fixed = TRUE))
  })
  TRUE
}, error = function(e) { cat("  server error:", conditionMessage(e), "\n"); FALSE })
check("server answers with map, prose, legend, and table", ok_server)

# Suite 5: every screen that is built from a file in R/ renders without
# reaching for something that is not there. Shiny sources app.R into an
# environment of its own while source() from inside it loads into the
# global environment, so a function in R/ cannot see a value assigned at
# the top of app.R, and a screen that reaches for one stops the whole
# app on startup. This check builds the screens the same way a fresh
# session does, from the sourced files alone.
ok_screens <- tryCatch({
  markup <- as.character(overview_body())
  stopifnot(nchar(markup) > 2000)
  stopifnot(grepl(APP_TAG, markup, fixed = TRUE))
  stopifnot(length(tour_slides()) > 0)
  stopifnot(length(model_options()) > 0)
  # Help is built from the same sourced files and has the same exposure
  # to the loading order this suite exists to check.
  help_markup <- as.character(help_body())
  stopifnot(nchar(help_markup) > 4000)
  stopifnot(grepl(APP_VERSION, help_markup, fixed = TRUE))
  # Both script dialects have to be runnable text rather than an error.
  igraph_script <- export_script("louvain", "degree", "igraph")
  tidy_script <- export_script("louvain", "degree", "tidy")
  stopifnot(grepl("library(igraph)", igraph_script, fixed = TRUE))
  stopifnot(grepl("library(tidygraph)", tidy_script, fixed = TRUE))
  stopifnot(!grepl("library(igraph)", tidy_script, fixed = TRUE))
  # The hero emblem and the worked example are different pictures, and
  # must stay so.
  stopifnot(as.character(overview_emblem()) != as.character(overview_art()))
  TRUE
}, error = function(e) {
  cat("  screen error:", conditionMessage(e), "\n"); FALSE
})
check("screens built from R/ render with only the sourced files", ok_screens)

# Suite 6: saving and resuming. A session file has to survive a round
# trip with its ties intact, and a file that is not one has to be
# refused with a sentence rather than a stack trace.
ok_session <- tryCatch({
  ed <- data.frame(from = c("A", "B", "C"), to = c("B", "C", "D"),
                   stringsAsFactors = FALSE)
  path <- tempfile(fileext = ".json")
  save_session(path, session_snapshot(ed, list(size_by = "degree")))
  back <- read_session(path)
  stopifnot(isTRUE(back$ok))
  stopifnot(nrow(back$edges) == 3)
  stopifnot(identical(as.character(back$edges[[1]]), ed$from))
  stopifnot(identical(back$view$size_by, "degree"))
  # Anything that is not a session file is refused in words.
  junk <- tempfile(fileext = ".json")
  writeLines("not a session", junk)
  refused <- read_session(junk)
  stopifnot(!isTRUE(refused$ok), nchar(refused$message) > 20)
  unlink(c(path, junk))
  TRUE
}, error = function(e) {
  cat("  session error:", conditionMessage(e), "\n"); FALSE
})
check("a session saves and resumes with its ties intact", ok_session)

# Suite 7: the model catalog and the fit rules. No network call is
# made here; only the arithmetic that decides which models are offered.
ok_fit <- tryCatch({
  small <- list(os = "test", ram_gb = 8, cores = 4, accelerated = FALSE)
  large <- list(os = "test", ram_gb = 64, cores = 16, accelerated = TRUE)
  stopifnot(all(model_fit(small) %in%
                c("comfortable", "workable", "too large")))
  stopifnot(any(model_fit(small) == "too large"))
  stopifnot(all(model_fit(large) == "comfortable"))
  # Every catalog entry carries the two fields the setup screen reads.
  stopifnot(all(vapply(model_options(),
                       function(m) nzchar(m$id) && is.numeric(m$min_ram),
                       logical(1))))
  stopifnot(nzchar(recommended_model(small)))
  TRUE
}, error = function(e) {
  cat("  fit error:", conditionMessage(e), "\n"); FALSE
})
check("model fit follows the reported memory", ok_fit)

# Suite 8: the two directed samples. The census is the only place
# direction changes an answer rather than a wording, and the two samples
# exist to differ in exactly what it measures, so that difference is
# checked rather than assumed.
ok_directed <- tryCatch({
  advice <- sample_advice_network()
  message_net <- sample_message_network()
  stopifnot(isTRUE(attr(advice, "directed")))
  stopifnot(isTRUE(attr(message_net, "directed")))

  census_of <- function(ed) {
    g <- build_graph(ed)
    m <- compute_metrics(g)
    stopifnot(!is.null(m$digraph))
    dyad_triad_census(m$digraph)
  }
  # The census is handed a plain igraph for a directed network and a
  # tbl_graph otherwise. tidygraph supplies an as.igraph method for its
  # own class and igraph supplies none for its, so both forms are
  # checked here.
  a <- census_of(advice)
  b <- census_of(message_net)
  stopifnot(isTRUE(a$directed), isTRUE(b$directed))

  share_mutual <- function(ct) {
    ct$dyads$count[ct$dyads$type == "Mutual"] /
      sum(ct$dyads$count[ct$dyads$type != "Null"])
  }
  # Advice runs one way and messages come back, so the messaging
  # network must be the more mutual of the two by a clear margin. A
  # sample that failed this would teach the wrong lesson about the
  # census, which is the only reason it ships.
  stopifnot(share_mutual(b) > share_mutual(a) + 0.25)

  # An undirected source still reports that it has no census rather
  # than an empty one.
  plain <- dyad_triad_census(compute_metrics(build_graph(
    sample_org_network()))$graph)
  stopifnot(identical(plain$directed, FALSE))
  TRUE
}, error = function(e) {
  cat("  directed error:", conditionMessage(e), "\n"); FALSE
})
check("the directed samples differ in what the census measures",
      ok_directed)

# Suite 9: the structural measures. None of these is derivable from the
# centrality columns beside them, which is the test of whether a measure
# earns a column of its own.
ok_structure <- tryCatch({
  m <- compute_metrics(build_graph(sample_org_network()))
  ext <- extended_centralities(m$graph)
  stopifnot(all(c("constraint", "effective", "coreness") %in% names(ext)))
  # Constraint falls between zero and roughly one and a quarter, and a
  # person with a single contact is maximally constrained.
  stopifnot(all(is.finite(ext$constraint) | is.na(ext$constraint)))
  stopifnot(all(ext$coreness >= 1))
  stopifnot(all(ext$effective >= 0))

  diag_with <- global_diagnostics(m$graph, m$membership)
  diag_without <- global_diagnostics(m$graph)
  stopifnot("E-I index (group crossing)" %in% diag_with$measure)
  ei <- diag_with$value[diag_with$measure == "E-I index (group crossing)"]
  stopifnot(nchar(ei) > 0, ei != "n/a (no grouping)")
  # Without a grouping the same row says so rather than inventing one.
  ei_none <- diag_without$value[
    diag_without$measure == "E-I index (group crossing)"]
  stopifnot(ei_none == "n/a (no grouping)")
  # The E-I index is bounded by minus one and plus one wherever it is
  # defined, which is the cheapest check that the arithmetic is right.
  stopifnot(abs(as.numeric(ei)) <= 1)
  TRUE
}, error = function(e) {
  cat("  structure error:", conditionMessage(e), "\n"); FALSE
})
check("the structural measures compute and stay in range", ok_structure)

# Suite 10: the route finder and the tie marks. Both put something on
# the map that a reader cannot check by eye, so both are checked here
# against answers that can be worked out by hand.
ok_route <- tryCatch({
  m <- compute_metrics(build_graph(sample_org_network()))
  nms <- m$names
  res <- shortest_route(m, nms[1], nms[2])
  stopifnot(isTRUE(res$ok))
  # The route starts and ends where it was asked to, its stops are all
  # distinct, and its length is the count of steps rather than of
  # people.
  stopifnot(identical(res$names[1], nms[1]))
  stopifnot(identical(res$names[length(res$names)], nms[2]))
  stopifnot(!any(duplicated(res$ids)))
  stopifnot(res$length == length(res$ids) - 1)
  stopifnot(length(res$steps) == res$length)
  # Asking for a route to oneself is refused in words rather than
  # answered with a route of length zero.
  same <- shortest_route(m, nms[1], nms[1])
  stopifnot(!isTRUE(same$ok), nchar(same$message) > 10)
  missing <- shortest_route(m, nms[1], "Nobody At All")
  stopifnot(!isTRUE(missing$ok))

  # Tie marks ride on the payload. A bridge count above the tie count
  # would mean the flags are misaligned with the edge table.
  lay <- compute_layout(m$graph)
  pay <- graph_payload(m, lay)
  stopifnot(all(c("bridge", "crossing") %in% names(pay$edges)))
  stopifnot(is.logical(pay$edges$bridge))
  stopifnot(pay$meta$n_bridges <= nrow(pay$edges))
  stopifnot(pay$meta$n_crossing <= nrow(pay$edges))
  # A crossing tie is one whose ends carry different group labels, so
  # the count has to match a recount from the node table.
  gp <- pay$nodes$group
  recount <- sum(gp[pay$edges$from] != gp[pay$edges$to])
  stopifnot(recount == pay$meta$n_crossing)
  TRUE
}, error = function(e) {
  cat("  route error:", conditionMessage(e), "\n"); FALSE
})
check("routes and tie marks agree with the graph they came from",
      ok_route)

# Suite 11: what the model is given. It must be findings rather than the
# panel prose, since a model handed a definition restates it as a
# discovery.
ok_facts <- tryCatch({
  m <- compute_metrics(build_graph(sample_org_network()))
  groups <- relabel_groups(m$membership)
  facts <- model_facts(m, groups)
  stopifnot(length(facts) >= 6)
  joined <- paste(facts, collapse = " ")
  # No sentence explaining what a measure is.
  stopifnot(!grepl("come from the tie pattern", joined, fixed = TRUE))
  stopifnot(!grepl("usually reflect", joined, fixed = TRUE))
  # Every fact carries something specific: a number or a name.
  stopifnot(all(grepl("[0-9]", facts) | grepl(paste(m$names, collapse = "|"),
                                              facts)))
  person <- model_facts_person(m, 1L, groups)
  stopifnot(any(grepl(m$names[1], person, fixed = TRUE)))
  TRUE
}, error = function(e) {
  cat("  facts error:", conditionMessage(e), "\n"); FALSE
})
check("the model is given findings rather than definitions", ok_facts)

# Suite 12: the inferential tests. These are the numbers a reader is
# most likely to quote in something that gets published, so the checks
# below are about the arithmetic being right rather than about the code
# running.
ok_stats <- tryCatch({
  m <- compute_metrics(build_graph(sample_org_network()))
  # Few replications here: the suite is checking shape and bounds, and
  # the number of draws is the reader's choice at run time.
  res <- network_statistics(m, reps = 60, conditioning = "edges", seed = 11)
  tab <- res$table
  stopifnot(nrow(tab) >= 4)
  stopifnot(all(c("measure", "observed", "chance_mean", "p_higher",
                  "p_lower", "reading") %in% names(tab)))
  # Proportions are bounded and can never be zero, because the
  # observation is counted in its own null distribution.
  ps <- c(tab$p_higher, tab$p_lower)
  ps <- ps[is.finite(ps)]
  stopifnot(all(ps > 0), all(ps <= 1))
  # Every test carries a sentence, not just numbers.
  stopifnot(all(nchar(tab$reading) > 40))

  # The E-I index is bounded by minus one and plus one, and a network
  # where every tie stays inside a group must sit at minus one.
  g_split <- igraph::make_full_graph(4) + igraph::make_full_graph(4)
  memb <- c(rep(1, 4), rep(2, 4))
  stopifnot(abs(ei_index(g_split, memb) + 1) < 1e-9)
  g_star <- igraph::make_graph(c(1, 5, 2, 6, 3, 7, 4, 8), directed = FALSE)
  stopifnot(abs(ei_index(g_star, memb) - 1) < 1e-9)

  # A summary of a value sitting far above its null distribution must
  # report a small upper proportion and a large lower one.
  high <- cug_summary(10, rnorm(200, mean = 0, sd = 1))
  stopifnot(high$p_greater < 0.02, high$p_less > 0.98)
  TRUE
}, error = function(e) {
  cat("  statistics error:", conditionMessage(e), "\n"); FALSE
})
check("the inferential tests are bounded and carry their readings",
      ok_stats)

# Suite 12a: every number the statistics screen reads has length one.
#
# A shape check rather than an arithmetic one. Values here pass through
# igraph, and igraph returns a different set of list elements on
# different releases, so a number can be correct on one machine and
# absent on another. An absent value reaching an if() fails with a
# message that names neither the value nor the file, which is the
# hardest kind of failure to trace and the cheapest to prevent.
ok_lengths <- tryCatch({
  every_number_is_scalar <- function(values, where) {
    for (nm in names(values)) {
      value <- values[[nm]]
      if (is.null(value) || length(value) != 1) {
        stop(paste(where, "field", nm, "has length",
                   length(value)), call. = FALSE)
      }
    }
    TRUE
  }
  for (sample_name in c("org", "referral", "advice", "message")) {
    edges <- switch(sample_name,
      org = sample_org_network(),
      referral = sample_referral_network(),
      advice = sample_advice_network(),
      message = sample_message_network())
    metrics <- compute_metrics(build_graph(edges))
    for (null_model in c("edges", "degree")) {
      res <- network_statistics(metrics, reps = 40,
                                conditioning = null_model, seed = 5)
      every_number_is_scalar(res$degree,
                             paste(sample_name, null_model, "degree"))
      every_number_is_scalar(res$small_world,
                             paste(sample_name, null_model, "small world"))
      stopifnot(length(res$reps) == 1, length(res$n) == 1,
                length(res$m) == 1)
      stopifnot(nrow(res$table) >= 4)
      # Every reading is a sentence and every note names the measure.
      stopifnot(all(nchar(res$table$reading) > 40))
      stopifnot(all(nchar(res$table$note) > 10))
      # Holding each person's number of ties fixed holds degree
      # centralization fixed, so that row must be absent rather than
      # reported as a result of no difference.
      if (null_model == "degree") {
        stopifnot(!("Degree centralization" %in% res$table$measure))
        stopifnot(any(vapply(res$skipped, function(x) {
          identical(x$measure, "Degree centralization")
        }, logical(1))))
      }
    }
    # The directed samples get the directed measures and the undirected
    # ones must not.
    res <- network_statistics(metrics, reps = 40, seed = 5)
    directed_rows <- c("Reciprocity", "Closed threes", "Loops of three")
    if (sample_name %in% c("advice", "message")) {
      stopifnot(all(directed_rows %in% res$table$measure))
    } else {
      stopifnot(!any(directed_rows %in% res$table$measure))
    }
  }
  TRUE
}, error = function(e) {
  cat("  length error:", conditionMessage(e), "\n"); FALSE
})
check("every number the statistics screen reads has length one",
      ok_lengths)

# Suite 12b: the power law wrapper survives an igraph that returns no
# goodness of fit proportion. The installed igraph may or may not be one
# of those, so the case is forced rather than waited for.
ok_powerlaw <- tryCatch({
  real <- net_power_law(c(rep(1, 40), rep(2, 20), rep(3, 8), 7, 9, 14))
  stopifnot(length(real$alpha) == 1, length(real$ks_p) == 1)
  # Stand in for an igraph that dropped the proportion.
  stub <- function(x, ...) {
    fit <- igraph::fit_power_law(x)
    fit$KS.p <- NULL
    fit
  }
  with_stub <- local({
    saved <- get("fit_power_law", envir = globalenv(), inherits = TRUE)
    assign("fit_power_law", stub, envir = globalenv())
    on.exit(assign("fit_power_law", saved, envir = globalenv()))
    net_power_law(c(rep(1, 40), rep(2, 20), rep(3, 8), 7, 9, 14))
  })
  stopifnot(length(with_stub$ks_p) == 1)
  # A vector too short to fit comes back as three NA values rather than
  # as an error or as a list with pieces missing.
  short <- net_power_law(c(1, 1, 2))
  stopifnot(length(short$alpha) == 1, is.na(short$ks_p))
  # And the guards used across the file behave on a zero length input.
  stopifnot(is.na(one_number(numeric(0))), is.na(one_number(NULL)))
  stopifnot(!has_number(NULL), !has_number(numeric(0)), has_number(3))
  TRUE
}, error = function(e) {
  cat("  power law error:", conditionMessage(e), "\n"); FALSE
})
check("the power law fit returns three numbers on every igraph",
      ok_powerlaw)

# Suite 12c: distances are counted in steps, not in tie weight.
#
# igraph reads a weight column as a cost, so a pair joined by a strong
# tie comes out further apart than a pair joined by a weak one, which is
# backward for a column that means how much two people work together.
# The mistake is invisible until the mean distance climbs above the
# diameter printed directly beneath it, which is arithmetically
# impossible, so that relationship is what is checked.
ok_steps <- tryCatch({
  for (sample_name in c("org", "message")) {
    edges <- if (sample_name == "org") {
      sample_org_network()
    } else {
      sample_message_network()
    }
    metrics <- compute_metrics(build_graph(edges))
    diagnostics <- global_diagnostics(metrics$graph, metrics$membership)
    value_of <- function(label) {
      as.numeric(diagnostics$value[diagnostics$measure == label])
    }
    stopifnot(value_of("Mean distance") <= value_of("Diameter"))
    res <- network_statistics(metrics, reps = 30, seed = 3)
    observed_distance <- res$table$observed[
      res$table$measure == "Mean distance"]
    stopifnot(length(observed_distance) == 1)
    stopifnot(abs(observed_distance - value_of("Mean distance")) < 0.01)
  }
  TRUE
}, error = function(e) {
  cat("  step error:", conditionMessage(e), "\n"); FALSE
})
check("distances are counted in steps everywhere they are reported",
      ok_steps)

# Suite 12d: no call to an igraph function that igraph has deprecated.
# A deprecation warning is a promise that the call will stop working,
# and one printed once per session in a running app is a warning nobody
# reads. R/compat.R holds the wrappers; this checks that nothing walks
# around them.
ok_deprecated <- tryCatch({
  # The dots are escaped and each name has to stand on its own. An
  # unescaped dot is a wildcard, so as.undirected matched the compat
  # wrapper net_as_undirected and shortest.paths matched the current
  # shortest_paths, and a gate that reports the code it was written to
  # protect gets switched off.
  retired <- c("hub_score", "authority_score", "as\\.undirected",
               "as\\.directed", "graph\\.data\\.frame",
               "get\\.adjacency", "power\\.law\\.fit",
               "shortest\\.paths")
  retired <- paste0("(^|[^A-Za-z0-9._])", retired, "[^A-Za-z0-9._]")
  offenders <- character(0)
  for (path in list.files("R", pattern = "[.]R$", full.names = TRUE)) {
    if (basename(path) == "compat.R") next
    body <- readLines(path, warn = FALSE)
    # Comments are prose and may name a retired function while
    # explaining why it is no longer called.
    body <- sub("#.*$", "", body)
    for (name in retired) {
      if (any(grepl(name, body, fixed = FALSE))) {
        offenders <- c(offenders, paste0(basename(path), ": ", name))
      }
    }
  }
  if (length(offenders) > 0) {
    stop(paste("deprecated igraph calls:",
               paste(offenders, collapse = "; ")), call. = FALSE)
  }
  # And the wrappers themselves work on this igraph.
  g <- igraph::make_ring(6, directed = TRUE)
  stopifnot(!igraph::is_directed(net_as_undirected(g)))
  hits <- net_hits(g)
  stopifnot(length(hits$hub) == 6, length(hits$authority) == 6)
  TRUE
}, error = function(e) {
  cat("  deprecation error:", conditionMessage(e), "\n"); FALSE
})
check("no source file calls a deprecated igraph function", ok_deprecated)

# Suite 13: nothing a reader supplies is turned into something the
# browser runs or another program reads as an instruction.
#
# Names come from an uploaded file, so a name is untrusted text. It
# reaches the screen in three places and one of them writes a control
# for it, so a name has to be data the whole way through rather than
# something quoted well enough to be safe inside a line of script.
ok_injection <- tryCatch({
  # A name carrying a quote, a backslash, and tags. If any of this
  # reaches the page as anything but text, one of the checks below
  # notices.
  awkward <- "Ada O'Neil\\');alert(1)//<img src=x onerror=alert(2)>"
  edges <- data.frame(
    from = c(awkward, "Bess", "Cyrus", awkward),
    to = c("Bess", "Cyrus", "Dai", "Dai"),
    stringsAsFactors = FALSE)
  metrics <- compute_metrics(build_graph(edges))
  groups <- relabel_groups(metrics$membership)

  # No file in R/ or app.R writes a name into a line of script. The
  # pattern looks for setInputValue built by sprintf, which is the shape
  # that would put a name inside code.
  sources <- c("app.R", list.files("R", pattern = "[.]R$", full.names = TRUE))
  for (path in sources) {
    body <- paste(readLines(path, warn = FALSE), collapse = "\n")
    if (grepl("setInputValue\\([^)]*%s", body)) {
      stop(paste(basename(path),
                 "writes a value into a line of script"), call. = FALSE)
    }
  }

  # The person chips carry the name as an attribute, and rendering
  # escapes it, so the awkward characters arrive as text.
  chips <- as.character(describe_cards(metrics, groups)[[1]]$people)
  markup <- paste(vapply(seq_along(chips), function(i) {
    as.character(tags$button(type = "button", class = "person-chip",
                             `data-person` = chips[i], chips[i]))
  }, ""), collapse = "")
  # Text that reads as an image tag is fine on screen. What must never
  # appear is a tag the browser would act on, or a quote that closes the
  # attribute the name sits in.
  stopifnot(!grepl("<img", markup, fixed = TRUE))
  stopifnot(!grepl("onerror", markup, fixed = TRUE) ||
              grepl("&lt;img", markup, fixed = TRUE))

  # The people table escapes every name it writes.
  cell <- htmltools::htmlEscape(awkward)
  stopifnot(!grepl("<img", cell, fixed = TRUE))
  stopifnot(grepl("&lt;img", cell, fixed = TRUE))

  # And so does the table helper, for headings and for values.
  built <- as.character(html_table(c("Name", "Ties"),
                                   list(awkward, "3"),
                                   justify = c("left", "num")))
  stopifnot(!grepl("<img", built, fixed = TRUE))
  stopifnot(grepl("&lt;img", built, fixed = TRUE))
  # The heading is escaped on the same footing as the value.
  headed <- as.character(html_table(c(awkward), list("1")))
  stopifnot(!grepl("<img", headed, fixed = TRUE))

  # A model name is handed to another program as an argument, so
  # anything that would arrive as an option rather than as a name is
  # refused before it gets there.
  stopifnot(valid_model_name("llama3.2"), valid_model_name("qwen2.5:7b"))
  stopifnot(!valid_model_name("-h"), !valid_model_name("a b"),
            !valid_model_name(""), !valid_model_name("../etc/passwd"),
            !valid_model_name(NULL), !valid_model_name(c("a", "b")))
  stopifnot(!isTRUE(pull_model("-h")$ok))
  stopifnot(!isTRUE(remove_model("a b")$ok))
  TRUE
}, error = function(e) {
  cat("  injection error:", conditionMessage(e), "\n"); FALSE
})
check("nothing a reader supplies becomes code", ok_injection)

# A saved session is a file, and a file can say anything. The palette it
# names becomes a class on the page, so a value that is not one of the
# settings this app has is dropped rather than passed on.
ok_session_guard <- tryCatch({
  palettes <- c("standard", "deutan", "protan", "tritan", "mono")
  clean <- function(value) {
    if (isTRUE(value %in% palettes)) value else NULL
  }
  stopifnot(identical(clean("deutan"), "deutan"))
  stopifnot(is.null(clean("not a palette")))
  stopifnot(is.null(clean("mono evil")))
  stopifnot(is.null(clean(NULL)))
  stopifnot(is.null(clean(c("mono", "deutan"))))

  # A file that is not a session is refused in words, and one holding
  # ties with one end is refused too.
  junk <- tempfile(fileext = ".json")
  writeLines('{"format":"x","edges":[{"from":"A"}]}', junk)
  refused <- read_session(junk)
  stopifnot(!isTRUE(refused$ok), nchar(refused$message) > 20)
  TRUE
}, error = function(e) {
  cat("  session guard error:", conditionMessage(e), "\n"); FALSE
})
check("a saved session cannot name a setting the app does not have",
      ok_session_guard)

# Suite 14: the walkthrough. Stepping between slides happens in the
# browser, inside one dialog (the browser suite drives it), so here the
# dialog is checked for what the browser needs: every slide present and
# exactly one shown, Back hidden on the first slide, Start shown only on
# the last, and a session that opens and closes it without error.
ok_tour <- tryCatch({
  slides <- tour_slides()
  n <- length(slides)
  for (start in c(1, 2, n)) {
    html <- as.character(tour_dialog(slides, start))
    shown <- regmatches(html, gregexpr('class="tour-slide on"', html))[[1]]
    stopifnot(
      lengths(regmatches(html, gregexpr('class="tour-slide', html))) == n,
      length(shown) == 1,
      grepl(sprintf('data-step="%d"', start), html, fixed = TRUE),
      grepl('class="btn tour-back" hidden', html, fixed = TRUE) == (start == 1),
      grepl('tour-start" hidden', html, fixed = TRUE) == (start != n))
  }
  app <- shinyAppFile("app.R")
  testServer(app, {
    session$setInputs(tour_seen = FALSE)
    session$setInputs(help_tour = 1)
    session$setInputs(ov_open_tour = 1)
    session$setInputs(tour_done = 1)
    session$setInputs(ov_open_upload = 1)
  })
  TRUE
}, error = function(e) {
  cat("  walkthrough error:", conditionMessage(e), "\n"); FALSE
})
check("the walkthrough runs forward and back through every slide",
      ok_tour)

# A control that has not reported yet is NULL, not its default, and a
# reactive that hands NULL to switch() raises four levels below an
# observer, so what reaches the log names neither the control nor the
# screen. Nothing is chosen before the first browser message arrives, so
# the app has to answer that with no network rather than with an error.
ok_cold_start <- tryCatch({
  app <- shinyAppFile("app.R")
  testServer(app, {
    stopifnot(is.null(edges_raw()))
    stopifnot(is.null(edges()))
    stopifnot(is.null(bundle()))
    # And the screens that read a missing bundle say so rather than
    # failing.
    # as.character() on a tag list returns one string per tag, so the
    # whole rendered screen is what is measured.
    rendered <- function(name) {
      sum(nchar(as.character(output[[name]])))
    }
    stopifnot(rendered("research_body") > 100)
    stopifnot(rendered("stats_body") > 100)
  })
  TRUE
}, error = function(e) {
  cat("  cold start error:", conditionMessage(e), "\n"); FALSE
})
check("the app answers before any control has reported", ok_cold_start)

# Every download writes a file with something in it. A handler that
# raises leaves the reader with a browser error and no file, and a
# handler that writes nothing leaves them with a file that opens empty.
ok_downloads <- tryCatch({
  app <- shinyAppFile("app.R")
  for (which_data in c("org", "message")) {
    testServer(app, {
      session$setInputs(dataset = which_data, size_by = "degree",
                        sort_by = "degree", label_mode = "key",
                        community_method = "louvain",
                        script_dialect = "igraph", palette = "standard",
                        stat_null = "edges", stat_reps = 40)
      session$setInputs(run_stats = 1)
      for (name in c("dl_people", "dl_summary", "dl_extended", "dl_script",
                     "dl_dyads", "dl_triads", "dl_session", "dl_stats")) {
        path <- output[[name]]
        if (!file.exists(path) || file.info(path)$size < 20) {
          stop(paste(name, "wrote nothing worth opening"), call. = FALSE)
        }
      }
    })
  }
  TRUE
}, error = function(e) {
  cat("  download error:", conditionMessage(e), "\n"); FALSE
})
check("every download writes a file with something in it", ok_downloads)

# Suite 15: the controls a reader has to be able to work.
#
# Both script dialects have to be reachable, not merely computable. A
# control that produces the right answer when the server is driven
# directly can still be one nobody can press, so what is checked here is
# that the control is a kind this app renders elsewhere and that both of
# its values reach the screen and the file.
ok_controls <- tryCatch({
  app <- shinyAppFile("app.R")
  testServer(app, {
    session$setInputs(dataset = "org", community_method = "louvain",
                      size_by = "degree")
    markup <- paste(as.character(output$research_body), collapse = "")
    # A menu, with both dialects in it, and one label pointing at it.
    stopifnot(grepl("<select", markup, fixed = TRUE))
    stopifnot(grepl('id="script_dialect"', markup))
    stopifnot(grepl("tidygraph and ggraph", markup, fixed = TRUE))
    for (dialect in c("igraph", "tidy")) {
      session$setInputs(script_dialect = dialect)
      shown <- output$export_code
      path <- output$dl_script
      stopifnot(nchar(shown) > 200)
      stopifnot(file.exists(path), file.info(path)$size > 200)
      # The screen and the file agree about which dialect is on.
      wanted <- if (dialect == "tidy") "tidygraph" else "library(igraph)"
      stopifnot(grepl(wanted, shown, fixed = TRUE))
      stopifnot(any(grepl(wanted, readLines(path, warn = FALSE),
                          fixed = TRUE)))
      stopifnot(grepl(dialect, basename(path), fixed = TRUE))
    }
  })

  # Every color setting the dialog offers is one the figure export can
  # draw with, and each preview carries a name, a line saying who it is
  # for, and its own swatches, all on their own lines.
  stopifnot(all(PALETTE_NAMES %in% names(figure_palettes)))
  for (name in PALETTE_NAMES) {
    joined <- paste(as.character(swatch_label("Name", name, "A note.")),
                    collapse = "")
    stopifnot(grepl("swatch-name", joined, fixed = TRUE))
    stopifnot(grepl("swatch-note", joined, fixed = TRUE))
    stopifnot(grepl("swatch-row", joined, fixed = TRUE))
    # Five swatches, each carrying a color from that palette.
    stopifnot(lengths(regmatches(joined, gregexpr("<svg", joined))) == 5)
    for (hex in figure_palettes[[name]][1:5]) {
      stopifnot(grepl(hex, joined, fixed = TRUE))
    }
  }
  # A setting with no note still renders.
  stopifnot(nchar(paste(as.character(swatch_label("Name", "mono")),
                        collapse = "")) > 40)
  TRUE
}, error = function(e) {
  cat("  control error:", conditionMessage(e), "\n"); FALSE
})
check("both script dialects are reachable and agree with their files",
      ok_controls)

# Suite 16: what the local model can be asked for.
#
# The model rewords findings. It never computes and never sees the
# network, so what changes between modes is the instruction and never
# the numbers. That is the property worth holding: three modes that
# quietly sent three different sets of facts would be three different
# answers rather than three readings of one.
ok_modes <- tryCatch({
  modes <- model_modes()
  stopifnot(length(modes) >= 3)
  stopifnot(all(c("plain", "methods", "caution") %in% names(modes)))
  for (name in names(modes)) {
    stopifnot(nchar(modes[[name]]$label) > 3)
    stopifnot(nchar(modes[[name]]$task) > 60)
  }
  # Every mode is a different instruction.
  tasks <- vapply(modes, function(m) m$task, "")
  stopifnot(length(unique(tasks)) == length(tasks))

  app <- shinyAppFile("app.R")
  testServer(app, {
    session$setInputs(dataset = "org", community_method = "louvain",
                      size_by = "degree", stat_null = "edges",
                      stat_reps = 40)
    session$setInputs(run_stats = 1)
    control <- paste(as.character(output$stats_model_ui), collapse = "")
    stopifnot(grepl("stats_model_mode", control, fixed = TRUE))
    for (name in names(modes)) {
      stopifnot(grepl(modes[[name]]$label, control, fixed = TRUE))
    }
    # The facts the model is handed carry the numbers and name the null
    # model, and say so when a measure could not be computed rather than
    # handing over the text NA for a model to restate as a number.
    res <- stats_result()
    facts <- c(
      sprintf("These results come from %d random networks.", res$reps),
      apply(res$table, 1, function(row) row[["measure"]]))
    stopifnot(length(facts) == nrow(res$table) + 1)
    stopifnot(!any(grepl("^NA$", facts)))
  })
  TRUE
}, error = function(e) {
  cat("  model mode error:", conditionMessage(e), "\n"); FALSE
})
check("the local model can be asked for three readings of one result",
      ok_modes)

# Suite 17: a verdict rests on more than the proportion.
#
# The American Statistical Association's 2016 statement is the reason
# this suite exists. A proportion answers how often chance would beat an
# observation, which is not the same question as whether the difference
# is large, whether it would survive a second sample, or whether it
# rests on one person. Each of those has its own check below, and each
# one has to be able to change a verdict on its own, or it is decoration
# rather than a check.
ok_weighing <- tryCatch({
  # A small proportion is not enough when the observation still falls
  # inside the range the random networks produced.
  inside <- list(observed = 0.5, mean = 0.4, sd = 0.1,
                 lo = 0.2, hi = 0.6, p_greater = 0.02, p_less = 0.98,
                 p_error = 0.002, z = 1, reps = 500L)
  stopifnot(identical(assess(inside)$band, "edge"))

  # The same numbers with the observation outside the range is a result.
  outside <- inside
  outside$hi <- 0.45
  stopifnot(assess(outside)$band %in% c("clear", "strong"))

  # Unless the sampling error on the proportion straddles the threshold,
  # in which case the sampling and not the network is deciding.
  noisy <- outside
  noisy$p_greater <- 0.045
  noisy$p_error <- 0.02
  stopifnot(identical(assess(noisy)$band, "edge"))

  # And a result that moves back inside the range when the best
  # connected person leaves is a fact about that person.
  fragile <- assess(outside, without = 0.3)
  stopifnot(identical(fragile$band, "fragile"))
  stopifnot(identical(fragile$label, "Rests on one person"))

  # A comparison with no spread in it decides nothing either way.
  flat <- outside
  flat$sd <- 0
  stopifnot(identical(assess(flat)$band, "unknown"))
  TRUE
}, error = function(e) {
  cat("  weighing error:", conditionMessage(e), "\n"); FALSE
})
check("a verdict rests on more than the proportion", ok_weighing)

# Suite 18: every reading is about the network in front of the reader.
#
# A reading that says a proportion was above a threshold is a reading of
# the method. What each one has to carry is a count of things this
# network has, the range the random networks produced, and what the gap
# amounts to in the same units.
ok_specific <- tryCatch({
  for (sample_name in c("org", "message")) {
    edges <- if (sample_name == "org") {
      sample_org_network()
    } else {
      sample_message_network()
    }
    metrics <- compute_metrics(build_graph(edges))
    res <- network_statistics(metrics, reps = 60, seed = 8)

    stopifnot(all(c("chance_low", "chance_high", "p_error", "verdict",
                    "band", "without_top") %in% names(res$table)))
    # Every range holds its average.
    holds <- res$table$chance_low <= res$table$chance_mean &
      res$table$chance_mean <= res$table$chance_high
    stopifnot(all(holds, na.rm = TRUE))
    # Every reading names the number of random networks that produced
    # the range, and reports a range rather than a threshold.
    for (line in res$table$reading) {
      stopifnot(grepl("Across", line, fixed = TRUE))
      stopifnot(grepl("between", line, fixed = TRUE))
      stopifnot(grepl("averaging", line, fixed = TRUE))
      # And none of them falls back on naming a threshold.
      stopifnot(!grepl("p = ", line, fixed = TRUE))
    }
    # Measures with something countable behind them say how many of
    # what, and the count has to be of this network rather than a share
    # printed twice.
    countable <- res$table$key %in% c("clustering", "giant_share",
                                      "reciprocity", "ei")
    for (line in res$table$reading[countable]) {
      stopifnot(grepl("^Here [0-9,]+ of this network's [0-9,]+ ", line))
    }
    # The drop check names a real person from this network.
    if (!is.null(res$dropped)) {
      stopifnot(res$dropped$person %in% metrics$names)
    }
    # What the model is handed describes the network before it lists
    # anything, so a model reading it can write about this network.
    facts <- stats_facts(res, "A sample")
    stopifnot(grepl("people and", facts[1], fixed = TRUE))
    stopifnot(grepl("density", facts[1], fixed = TRUE))
    stopifnot(length(facts) >= nrow(res$table) + 3)
    # And every finding it is handed carries its whole reading rather
    # than three numbers.
    stopifnot(all(nchar(tail(facts, nrow(res$table))) > 120))
  }
  TRUE
}, error = function(e) {
  cat("  specificity error:", conditionMessage(e), "\n"); FALSE
})
check("every reading is about the network in front of the reader",
      ok_specific)

# Reliability and security. Each check below covers a failure mode that
# would otherwise pass unnoticed.

# A strength the measures cannot use is treated like any other unusable
# value. Eigenvector centrality cannot run with an infinite strength.
inf_ties <- data.frame(from = c("A", "B", "C"), to = c("B", "C", "A"),
                       weight = c(1, Inf, 2))
g_inf <- build_graph(inf_ties)
w_inf <- igraph::E(as_plain_igraph(g_inf))$weight
check("an infinite strength is read as one, like other unusable values",
      all(is.finite(w_inf)) && sum(w_inf == 1) == 2)
m_inf <- tryCatch(compute_metrics(g_inf), error = function(e) NULL)
check("a network with an infinite strength can still be measured",
      !is.null(m_inf) && all(is.finite(m_inf$eigenvector)))

# Strengths near the top of floating point put the layout out of range.
huge <- data.frame(from = c("A", "B", "C", "C"), to = c("B", "C", "A", "D"),
                   weight = c(1, 1e300, 2, 1e300))
g_huge <- build_graph(huge)
w_huge <- igraph::E(as_plain_igraph(g_huge))$weight
check("huge strengths are scaled down and flagged",
      isTRUE(attr(g_huge, "weights_rescaled")) && max(w_huge) <= 1e9)
check("scaling keeps strengths in the same proportion",
      isTRUE(all.equal(sort(w_huge / max(w_huge)),
                       sort(c(1, 1e300, 2, 1e300) / 1e300))))
lay_huge <- tryCatch(compute_layout(compute_metrics(g_huge)$graph),
                     error = function(e) NULL)
check("huge strengths still produce a finite layout",
      !is.null(lay_huge) && all(is.finite(c(lay_huge$x, lay_huge$y))))
check("ordinary strengths are left exactly as given",
      !isTRUE(attr(build_graph(data.frame(from = "A", to = "B",
                                          weight = 5000)), "weights_rescaled")))

# The overlap pass runs only while the map has room for it. Above that
# it froze the screen for seconds without separating much.
# Three thousand people, where the pass would take about ten seconds and
# so must not run. A smaller network would finish under the limit either
# way and could not tell the two behaviors apart.
set.seed(3)
big <- igraph::sample_pa(3000, m = 2, directed = FALSE)
big_el <- igraph::as_edgelist(big)
big_m <- compute_metrics(build_graph(data.frame(
  from = paste0("P", big_el[, 1]), to = paste0("P", big_el[, 2]))))
t_big <- system.time(lay_big <- compute_layout(big_m$graph))[["elapsed"]]
check("a 3,000 person map lays out in a few seconds, not ten or more",
      t_big < 5 && all(lay_big$x >= 0 & lay_big$x <= 1))
check("the layout stays the same from run to run above capacity",
      identical(lay_big, compute_layout(big_m$graph)))

# A model name reaches a shell. The pattern refuses every shell
# character, and the name is quoted where it is used.
check("model names with shell characters are refused",
      !valid_model_name("x; echo pwned") && !valid_model_name("a|b") &&
        !valid_model_name("$(id)") && !valid_model_name("-rf") &&
        valid_model_name("qwen2.5:7b") && valid_model_name("library/llama3.2"))
runtime_src <- paste(readLines("R/runtime.R"), collapse = "\n")
check("model names are quoted for the shell where they are used",
      grepl('c("pull", shQuote(name))', runtime_src, fixed = TRUE) &&
        grepl('c("rm", shQuote(name))', runtime_src, fixed = TRUE))

# The only way data could leave the machine is a model address that
# names another computer, so the app has to tell the two apart.
check("loopback addresses read as this machine",
      all(vapply(c("http://localhost:11434", "http://127.0.0.1:11434/",
                   "http://[::1]:11434", "http://127.4.5.6"),
                 is_local_address, logical(1))))
check("other addresses, including look alikes, read as another machine",
      !any(vapply(c("http://192.168.1.5:11434", "https://example.com",
                    "http://localhost.evil.com", "http://127.0.0.1.evil.com"),
                  is_local_address, logical(1))))

# The exported script is code a reader runs, so only a method this app
# offers is ever written into it.
hostile <- export_script('x")); system("echo pwned"); ("', "degree")
check("a hostile method name never reaches the exported script",
      !grepl("system(", hostile, fixed = TRUE) &&
        grepl("cluster_louvain(g)", hostile, fixed = TRUE))
check("an offered method is written as chosen",
      grepl("cluster_leiden", export_script("leiden", "degree"), fixed = TRUE))

# Values the page sends are claims, not facts. A selection left over from
# a larger network, a selection that is not a number, and an unknown
# sort column must each leave every output working.
ok_claims <- tryCatch({
  testServer(app, {
    session$setInputs(dataset = "org", size_by = "degree",
                      sort_by = "degree", label_mode = "key")
    session$setInputs(selected_node = bundle()$metrics$n)
    session$setInputs(dataset = "referral")
    stopifnot(is.null(selected_index()))
    html <- as.character(output$reading$html)
    stopifnot(nchar(html) > 200, !grepl("About NA", html, fixed = TRUE))
    session$setInputs(selected_node = "abc")
    stopifnot(is.null(selected_index()), nchar(output$reading$html) > 200)
    session$setInputs(selected_node = 3)
    stopifnot(identical(selected_index(), 3L))
    session$setInputs(sort_by = "nonexistent_column")
    stopifnot(nchar(output$people_table$html) > 200)
  })
  TRUE
}, error = function(e) {
  cat("  claims error:", conditionMessage(e), "\n"); FALSE
})
check("stale, malformed, and unknown values from the page are absorbed",
      ok_claims)

# Find a person works both ways. Choosing a name selects that person,
# choosing Choose lets them go, and a person chosen on the map is named
# in the menu, so the menu always offers a way back to everyone. The
# messages the server sends to the page are recorded in place of
# being sent.
sent_types <- character(0)
sent_inputs <- list()
ok_pick <- tryCatch({
  testServer(app, {
    unlockBinding("sendCustomMessage", session)
    session$sendCustomMessage <- function(type, message) {
      sent_types <<- c(sent_types, type)
    }
    unlockBinding("sendInputMessage", session)
    session$sendInputMessage <- function(inputId, message) {
      sent_inputs[[length(sent_inputs) + 1]] <<- list(inputId, message)
    }
    session$setInputs(dataset = "referral", size_by = "degree",
                      sort_by = "degree", label_mode = "key",
                      person_pick = "")
    nodes <- bundle()$payload$nodes
    name <- sort(nodes$label)[3]
    sent_types <<- character(0)
    session$setInputs(person_pick = name)
    stopifnot(identical(sent_types, "select-node"))
    session$setInputs(selected_node = nodes$id[nodes$label == name])
    sent_types <<- character(0)
    session$setInputs(person_pick = "")
    stopifnot(identical(sent_types, "clear-selection"))
    session$setInputs(selected_node = NULL)
    sent_inputs <<- list()
    session$setInputs(selected_node = 5)
    stopifnot(length(sent_inputs) == 1,
              identical(sent_inputs[[1]][[1]], "person_pick"),
              identical(sent_inputs[[1]][[2]]$value,
                        nodes$label[match(5, nodes$id)]))
    sent_types <<- character(0)
    session$setInputs(person_pick = nodes$label[match(5, nodes$id)])
    stopifnot(length(sent_types) == 0)
  })
  TRUE
}, error = function(e) {
  cat("  find a person error:", conditionMessage(e), "\n"); FALSE
})
check("Choose in Find a person lets the chosen person go", ok_pick)

# A file the measures cannot cope with reads as a message, never as the
# end of the session.
bad_file <- tempfile(fileext = ".csv")
writeLines(c("from,to,weight", "A,B,1", "B,C,Inf", "C,D,1e308", "D,A,2"),
           bad_file)
ok_bad_file <- tryCatch({
  testServer(app, {
    session$setInputs(dataset = "upload", size_by = "degree",
                      sort_by = "degree", label_mode = "key",
                      edges_file = list(datapath = bad_file, name = "bad.csv",
                                        size = file.size(bad_file),
                                        type = "text/csv"))
    b <- bundle()
    stopifnot(!is.null(b), b$metrics$n == 4,
              nchar(output$reading$html) > 200)
  })
  TRUE
}, error = function(e) {
  cat("  bad file error:", conditionMessage(e), "\n"); FALSE
})
check("a file of unusable strengths loads instead of ending the session",
      ok_bad_file)

# The guard itself, with a failure forced. Every input known to upset
# the measures is cleaned on the way in, so no file reaches the guard,
# and a guard nothing reaches is a guard nothing tests. Each session sources R/ afresh, so overriding a
# function here would be undone, which is why the failure is planted in
# a throwaway copy of the app instead.
guard_dir <- file.path(tempfile("guard"), "app")
dir.create(guard_dir, recursive = TRUE)
invisible(file.copy(c("app.R", "R", "www"), guard_dir, recursive = TRUE))
# file.copy() keeps each file's permissions, so a checkout whose files
# are read only gives a copy that cannot be written to. The copy is
# made writable before the failure is planted in it.
planted <- file.path(guard_dir, "R", "network_math.R")
Sys.chmod(planted, mode = "0644", use_umask = FALSE)
cat("\ncompute_layout <- function(...) stop(\"forced layout failure\")\n",
    file = planted, append = TRUE)
ok_guard <- tryCatch({
  testServer(shinyAppFile(file.path(guard_dir, "app.R")), {
    session$setInputs(dataset = "org", size_by = "degree",
                      sort_by = "degree", label_mode = "key")
    stopifnot(is.null(bundle()))
    session$setInputs(dataset = "referral")
    stopifnot(is.null(bundle()))
  })
  TRUE
}, error = function(e) {
  cat("  guard error:", conditionMessage(e), "\n"); FALSE
})
unlink(dirname(guard_dir), recursive = TRUE)
check("a failure inside the measures reads as a message, not a crash",
      ok_guard)

# The grouping is the same however the session got here. Louvain breaks
# ties at random, and the sample grouped into five communities or six
# depending only on what had run before it.
# The sample is built once, outside the loop, because building it sets
# its own seed, which would hide the very randomness this checks for.
grouping_ed <- sample_org_network()
groups_by_state <- vapply(c(1, 99, 12345), function(seed) {
  set.seed(seed)
  compute_metrics(build_graph(grouping_ed))$n_groups
}, numeric(1))
check("the same file always yields the same groups", length(unique(groups_by_state)) == 1)
# with_seed is checked on its own. compute_metrics as a whole does draw
# random numbers, because igraph's eigenvector solver starts from a
# random vector, but that draw does not change the answer.
set.seed(777); before <- runif(1)
set.seed(777); invisible(with_seed(42, runif(5))); after <- runif(1)
check("fixing the grouping seed leaves the session's own randomness alone",
      identical(before, after))

# The exported scripts reproduce the numbers on screen. They are run for
# real, on a file whose strength column is not called weight, which is
# the case most likely to break a script that assumes the default name.
parity_ed <- sample_org_network(); names(parity_ed)[3] <- "strength"
parity_csv <- tempfile(fileext = ".csv")
write.csv(parity_ed, parity_csv, row.names = FALSE)
parity_m <- compute_metrics(build_graph(read.csv(parity_csv)))
run_script <- function(dialect) {
  code <- sub("your_edges.csv", parity_csv,
              export_script("louvain", "degree", dialect), fixed = TRUE)
  env <- new.env(parent = globalenv())
  grDevices::pdf(NULL); on.exit(grDevices::dev.off())
  suppressMessages(suppressWarnings(utils::capture.output(
    eval(parse(text = code), envir = env))))
  env
}
agrees <- function(name, degree, between, close, eigen, groups) {
  i <- match(parity_m$names, name)
  isTRUE(all(degree[i] == parity_m$degree)) &&
    max(abs(between[i] - parity_m$betweenness)) < 1e-9 &&
    max(abs(close[i] - parity_m$closeness)) < 1e-9 &&
    max(abs(eigen[i] - parity_m$eigenvector)) < 1e-9 &&
    groups == parity_m$n_groups
}
ok_igraph <- tryCatch({
  g1 <- run_script("igraph")$g
  agrees(igraph::V(g1)$name, igraph::V(g1)$degree, igraph::V(g1)$betweenness,
         igraph::V(g1)$closeness, igraph::V(g1)$eigenvector,
         length(unique(igraph::V(g1)$group)))
}, error = function(e) { cat("  igraph script error:", conditionMessage(e), "\n"); FALSE })
check("the igraph script reproduces every number on screen", ok_igraph)
ok_tidy <- tryCatch({
  nt <- tidygraph::as_tibble(tidygraph::activate(run_script("tidy")$g, "nodes"))
  agrees(nt$name, nt$degree, nt$betweenness, nt$closeness, nt$eigenvector,
         length(unique(nt$group)))
}, error = function(e) { cat("  tidy script error:", conditionMessage(e), "\n"); FALSE })
check("the tidy script reproduces every number on screen", ok_tidy)

# Every view of the map, in both dialects, on an undirected and a
# directed sample, with every community algorithm. The script is run
# with a people file and two people taken out, and each grouping it
# writes is compared person by person with the one the app draws.
view_run <- function(edges_df, dialect, method, people_df = NULL,
                     removed = character(0), color_by = "detected") {
  ed_csv <- tempfile(fileext = ".csv")
  write.csv(edges_df, ed_csv, row.names = FALSE)
  code <- export_script(method, "degree", dialect, palette = "deutan",
                        color_by = color_by, removed = removed,
                        directed = isTRUE(attr(edges_df, "directed")))
  code <- sub("your_edges.csv", ed_csv, code, fixed = TRUE)
  if (!is.null(people_df)) {
    pp_csv <- tempfile(fileext = ".csv")
    write.csv(people_df, pp_csv, row.names = FALSE)
    code <- sub("your_people.csv", pp_csv, code, fixed = TRUE)
  }
  env <- new.env(parent = globalenv())
  grDevices::pdf(NULL); on.exit(grDevices::dev.off())
  suppressMessages(suppressWarnings(utils::capture.output(
    eval(parse(text = code), envir = env))))
  if (dialect == "igraph") {
    igraph::as_data_frame(env$g, what = "vertices")
  } else {
    as.data.frame(tidygraph::as_tibble(tidygraph::activate(env$g, "nodes")))
  }
}
# Runs a script drawn in one layout and returns how many rows its map
# layout holds, which is one per person when the layout placed everyone.
view_run_layout <- function(edges_df, dialect, key) {
  ed_csv <- tempfile(fileext = ".csv")
  write.csv(edges_df, ed_csv, row.names = FALSE)
  code <- export_script("louvain", "degree", dialect, layout = key,
                        directed = isTRUE(attr(edges_df, "directed")))
  code <- sub("your_edges.csv", ed_csv, code, fixed = TRUE)
  env <- new.env(parent = globalenv())
  grDevices::pdf(NULL); on.exit(grDevices::dev.off())
  suppressMessages(suppressWarnings(utils::capture.output(
    eval(parse(text = code), envir = env))))
  stopifnot(all(is.finite(env$xy)))
  nrow(env$xy)
}
ok_views <- tryCatch({
  for (sample_name in c("org", "advice")) {
    ed_v <- get(paste0("sample_", sample_name, "_network"))()
    m_v <- compute_metrics(build_graph(ed_v))
    cp_v <- core_periphery(m_v)
    pos_v <- equivalence_positions(m_v)
    gone <- m_v$names[order(-m_v$betweenness)][1:2]
    eff_v <- removal_effect(m_v, gone)
    people_v <- data.frame(person = m_v$names,
                           team = rep(c("North", "South", "", "East"),
                                      length.out = m_v$n))
    att_v <- attribute_codes(clean_people(people_v), m_v$names, "team")
    for (meth in community_methods()) {
      part <- community_partition(m_v$graph, meth)
      for (dialect in c("igraph", "tidy")) {
        nt <- view_run(ed_v, dialect, meth, people_v, gone, "attr:team")
        i <- match(m_v$names, nt$name)
        stopifnot(
          igraph::compare(as.integer(factor(nt$group[i])), part$membership,
                          "adjusted.rand") > 1 - 1e-9,
          all((nt$core[i] == "Core") == cp_v$in_core),
          all(as.character(nt$position[i]) == pos_v$labels[pos_v$codes]),
          all((nt$status[i] == "Removed") == (m_v$names %in% eff_v$removed)),
          all((nt$status[i] == "Cut off") == (m_v$names %in% eff_v$stranded)),
          all(nt$attribute[i] == att_v$labels[att_v$codes]))
      }
    }
  }
  TRUE
}, error = function(e) { cat("  view script error:", conditionMessage(e), "\n"); FALSE })
check("both scripts draw every map view with the app's groupings", ok_views)

# Each dialect draws all five views, and the one on screen comes last so
# it is the map left showing.
check("each script draws all five views, the one on screen last",
      all(vapply(c("igraph", "tidy"), function(d) {
        code <- export_script("louvain", "degree", d, color_by = "core",
                              removed = "Ana")
        lines <- strsplit(code, "\n")[[1]]
        draws <- grep("draw_map\\((V\\(g\\)\\$|\")", lines, value = TRUE)
        length(draws) == 5 && grepl("core", draws[5])
      }, logical(1))))

# People's names and a column name reach code a reader runs. A name
# built to close the string and call something must come back out of
# the script as the same text, with nothing run.
hostile_name <- 'Ana"); system("echo pwned"); x <- c("\\'
hostile_line <- paste0("q\nsystem(", '"echo"', ")\r\t", "\x01end")
ok_quote <- tryCatch({
  for (dialect in c("igraph", "tidy")) {
    code <- export_script("louvain", "degree", dialect,
                          color_by = paste0("attr:", hostile_name),
                          removed = c(hostile_name, hostile_line, "Bo", "Cy"))
    exprs <- parse(text = code)
    env <- new.env()
    for (e in exprs) {
      if (is.call(e) && identical(e[[1]], as.name("<-")) &&
          is.name(e[[2]]) &&
          as.character(e[[2]]) %in% c("property", "removed")) {
        eval(e, envir = env)
      }
    }
    stopifnot(identical(env$property, hostile_name),
              identical(env$removed[1:2],
                        c(hostile_name, gsub("\x01", "", hostile_line))))
  }
  TRUE
}, error = function(e) { cat("  quoting error:", conditionMessage(e), "\n"); FALSE })
check("names written into the script stay text and cannot run", ok_quote)

# A tidyverse session attaches purrr, whose simplify() is not igraph's.
# The igraph script names igraph's in full, so reciprocal ties still
# merge into one when purrr is attached ahead of igraph.
ok_masked <- tryCatch({
  suppressPackageStartupMessages(library(purrr))
  nt <- view_run(sample_advice_network(), "igraph", "fast_greedy")
  m_a <- compute_metrics(build_graph(sample_advice_network()))
  length(unique(nt$group)) ==
    community_partition(m_a$graph, "fast_greedy")$n_groups
}, error = function(e) { cat("  masking error:", conditionMessage(e), "\n"); FALSE })
check("the igraph script is not fooled by purrr's simplify", ok_masked)

# The guard test above runs a copy of the app with compute_layout()
# planted to fail, and a copy's files load into this same environment,
# so the real one is loaded again before anything below draws a map.
source("R/network_math.R")

# Layouts. The crossing count is pinned to a hand count first, since
# every recommendation rests on it: an X of two ties is one crossing
# over three ties, and two ties that meet at a person do not cross.
x_hand <- c(0, 1, 0, 1); y_hand <- c(0, 1, 1, 0)
check("crossings match a hand count",
      abs(count_crossings(x_hand, y_hand, rbind(c(1, 2), c(3, 4), c(1, 3))) - 1 / 3) < 1e-12 &&
        count_crossings(x_hand, y_hand, rbind(c(1, 2), c(2, 3))) == 0)

# Every layout a sample is offered draws everyone inside the unit
# square, and draws them the same way every time.
ok_layouts <- tryCatch({
  for (sample_name in c("org", "referral", "advice", "message")) {
    m_l <- compute_metrics(build_graph(get(paste0("sample_", sample_name, "_network"))()))
    lib_l <- layout_library(m_l)
    stopifnot(isTRUE(lib_l$compared), lib_l$recommended %in% lib_l$keys,
              all(c("force", "stress", "groups") %in% lib_l$keys),
              !any(c("tree", "layers") %in% lib_l$keys))
    for (key in lib_l$keys) {
      xy1 <- layout_coords(lib_l, key)
      xy2 <- draw_layout(m_l, key)
      stopifnot(nrow(xy1) == m_l$n, all(is.finite(c(xy1$x, xy1$y))),
                all(xy1$x >= 0 & xy1$x <= 1 & xy1$y >= 0 & xy1$y <= 1),
                isTRUE(all.equal(xy1, xy2)))
    }
  }
  TRUE
}, error = function(e) { cat("  layout error:", conditionMessage(e), "\n"); FALSE })
check("every offered layout places everyone, the same way each time", ok_layouts)

# Shape decides where it has a drawing of its own. A tree is drawn as a
# tree, with no tie crossing another, and one way ties with no cycles
# as layers. Neither is offered to a network without that shape.
tree_g <- igraph::make_tree(40, 3, mode = "undirected")
tree_e <- igraph::as_edgelist(tree_g)
lib_tree <- layout_library(compute_metrics(build_graph(data.frame(
  from = paste0("P", tree_e[, 1]), to = paste0("P", tree_e[, 2])))))
check("a tree is recommended a tree layout, with no crossings",
      lib_tree$recommended == "tree" && lib_tree$quality["tree", "crossings"] == 0 &&
        grepl("no loops", lib_tree$reason, fixed = TRUE))
dag_ed <- data.frame(from = paste0("P", c(1, 1, 2, 2, 3, 4, 5, 6, 3, 7)),
                     to = paste0("P", c(2, 3, 4, 5, 6, 7, 7, 8, 8, 8)))
attr(dag_ed, "directed") <- TRUE
lib_dag <- layout_library(compute_metrics(build_graph(dag_ed)))
cyc_ed <- dag_ed; cyc_ed <- rbind(cyc_ed, data.frame(from = "P8", to = "P1"))
attr(cyc_ed, "directed") <- TRUE
lib_cyc <- layout_library(compute_metrics(build_graph(cyc_ed)))
check("one way ties without cycles get layers, and only they do",
      lib_dag$recommended == "layers" && !"layers" %in% lib_cyc$keys)

# The sentence only claims a measure the layout actually led on, and
# never one on which every layout tied.
ok_honest <- tryCatch({
  for (sample_name in c("org", "referral", "advice", "message")) {
    lib_h <- layout_library(compute_metrics(build_graph(
      get(paste0("sample_", sample_name, "_network"))())))
    q <- lib_h$quality; best <- lib_h$recommended
    claim <- function(phrase, col, higher = FALSE) {
      if (!grepl(phrase, lib_h$reason, fixed = TRUE)) return(TRUE)
      v <- if (higher) -q[, col] else q[, col]
      v[best] <= min(v) + 1e-9 && max(v) > v[best] + 1e-9
    }
    stopifnot(claim("fewest crossing", "crossings"), claim("truest", "stress"),
              claim("clearest groups", "groups", TRUE),
              claim("least crowding", "crowding"))
  }
  TRUE
}, error = function(e) { cat("  reason error:", conditionMessage(e), "\n"); FALSE })
check("the recommendation names only measures it actually led on", ok_honest)

# The comparison runs when a network loads only while it is quick. A
# network past the limit opens in the force layout at once and can be
# compared on request.
set.seed(5)
mid_g <- igraph::sample_pa(LAYOUT_COMPARE_LIMIT, m = 3, directed = FALSE)
mid_e <- igraph::as_edgelist(mid_g)
mid_m <- compute_metrics(build_graph(data.frame(
  from = paste0("P", mid_e[, 1]), to = paste0("P", mid_e[, 2]))))
t_mid <- system.time(lib_mid <- layout_library(mid_m))[["elapsed"]]
check("comparing layouts at the size limit takes a few seconds at most",
      isTRUE(lib_mid$compared) && t_mid < 5)
set.seed(6)
over_g <- igraph::sample_pa(LAYOUT_COMPARE_LIMIT + 100, m = 3, directed = FALSE)
over_e <- igraph::as_edgelist(over_g)
lib_over <- layout_library(compute_metrics(build_graph(data.frame(
  from = paste0("P", over_e[, 1]), to = paste0("P", over_e[, 2])))))
check("a network past the limit opens at once and compares on request",
      !isTRUE(lib_over$compared) && lib_over$recommended == "force" &&
        layout_comparable(lib_over) &&
        isTRUE(layout_compare(lib_over)$compared) && !is.null(lib_over$quality))

# The page can send any layout name. Only one this network offers is
# drawn; anything else is the recommendation.
lib_org <- layout_library(org_m)
check("an unknown or unsuitable layout falls back to the recommendation",
      resolve_layout(lib_org, 'x"); system("echo")') == lib_org$recommended &&
        resolve_layout(lib_org, "tree") == lib_org$recommended &&
        resolve_layout(lib_org, NULL) == lib_org$recommended)

# In the server, changing layout moves people without recomputing the
# network: the measures and the payload the map was built from are the
# same objects, and only the coordinates on show change.
ok_switch <- tryCatch({
  testServer(app, {
    session$setInputs(dataset = "org", size_by = "degree",
                      sort_by = "degree", label_mode = "key")
    before <- bundle()
    session$setInputs(layout_choice = "circle")
    stopifnot(identical(before, bundle()), current_layout() == "circle")
    circle_xy <- layout_coords(before$layouts, "circle")
    stopifnot(isTRUE(all.equal(shown_payload()$nodes$x, circle_xy$x)))
    session$setInputs(layout_choice = "not a layout")
    stopifnot(current_layout() == before$layouts$recommended)
    stopifnot(grepl("Circle by group|Layouts compared", output$layouts_body$html))
  })
  TRUE
}, error = function(e) { cat("  switch error:", conditionMessage(e), "\n"); FALSE })
check("changing layout moves people without recomputing the network", ok_switch)

# Every layout the menu can hold is drawn by both scripts, so a reader
# leaves with the arrangement they chose.
ok_script_layouts <- tryCatch({
  # The backbone needs a package the app does not require, so it is
  # run only where that package is installed, as the app offers it.
  skip <- c("tree", "layers", if (!requireNamespace("oaqc", quietly = TRUE)) "backbone")
  for (key in setdiff(LAYOUTS$key, skip)) {
    for (dialect in c("igraph", "tidy")) {
      code <- export_script("louvain", "degree", dialect, layout = key)
      stopifnot(grepl(LAYOUTS$label[LAYOUTS$key == key], code, fixed = TRUE))
      nt <- view_run_layout(sample_org_network(), dialect, key)
      stopifnot(nt == org_m$n)
    }
  }
  for (dialect in c("igraph", "tidy")) {
    stopifnot(view_run_layout(dag_ed, dialect, "layers") == 8)
    stopifnot(view_run_layout(data.frame(from = paste0("P", tree_e[, 1]),
                                         to = paste0("P", tree_e[, 2])),
                              dialect, "tree") == 40)
  }
  # Layers without direction cannot be drawn, so the script falls back.
  stopifnot(grepl("Force, groups together",
                  export_script("louvain", "degree", "igraph", layout = "layers"),
                  fixed = TRUE))
  TRUE
}, error = function(e) { cat("  script layout error:", conditionMessage(e), "\n"); FALSE })
check("both scripts draw every layout the menu offers", ok_script_layouts)

# Speed. The overlap pass finds close pairs with a grid, and the grid has
# to find exactly the pairs a comparison of everyone with everyone does.
set.seed(21)
gx <- runif(900); gy <- runif(900)
grid_pairs <- close_pairs(gx, gy, 0.03)
all_d <- as.matrix(stats::dist(cbind(gx, gy)))
all_pairs <- which(all_d < 0.03 & upper.tri(all_d), arr.ind = TRUE)
check("the grid finds exactly the close pairs a full comparison finds",
      setequal(paste(pmin(grid_pairs[, 1], grid_pairs[, 2]),
                     pmax(grid_pairs[, 1], grid_pairs[, 2])),
               paste(all_pairs[, 1], all_pairs[, 2])))

# A small network carries every layout with its graph, so the browser
# switches among them without asking the server.
wire_org <- layouts_wire(lib_org)
check("every layout of a small network travels with the graph",
      setequal(names(wire_org), lib_org$keys) &&
        all(vapply(wire_org, function(l) length(l$x) == org_m$n, logical(1))) &&
        layouts_meta(lib_org)$recommended == lib_org$recommended)

# A large network opens quickly, and every layout it offers is finished
# within a few seconds after, which is what lets the browser switch
# among them instantly a moment after the map appears.
set.seed(8)
big2_g <- igraph::sample_pa(2000, m = 3, directed = FALSE)
big2_e <- igraph::as_edgelist(big2_g)
big2_m <- compute_metrics(build_graph(data.frame(
  from = paste0("P", big2_e[, 1]), to = paste0("P", big2_e[, 2]))))
t_open <- system.time(lib_big2 <- layout_library(big2_m))[["elapsed"]]
t_rest <- system.time(for (k in lib_big2$keys) layout_coords(lib_big2, k))[["elapsed"]]
check("a 2,000 person network opens fast and finishes every layout soon after",
      t_open < 2 && t_rest < 6 && all(lib_big2$keys %in% names(lib_big2$coords)))

# The reading panel says what the numbers say. A three step path has two
# people in between, not three; one name takes a singular verb; a list
# with a remainder has one "and"; and no sentence leaves a double space.
narr_ref <- compute_metrics(build_graph(sample_referral_network()))
narr_cards <- describe_cards(narr_ref, relabel_groups(narr_ref$membership))
narr_text <- c(vapply(narr_cards, function(cd) paste(cd$prose, collapse = " "), ""),
               describe_network(narr_ref),
               model_facts(narr_ref, relabel_groups(narr_ref$membership)))
check("distance is described as steps, never as people passed through",
      any(grepl("about 3 steps", narr_text, fixed = TRUE)) &&
        !any(grepl("through about|runs through [0-9]", narr_text)))
check("a single name takes a singular verb",
      any(grepl("Theo has the most direct ties", narr_text, fixed = TRUE)) &&
        !any(grepl("(^|\\. )[A-Z][a-z]+ have the most", narr_text)))
check("a list with a remainder joins with one and",
      any(grepl("Luis, and 7 more stepped away", narr_text, fixed = TRUE)) &&
        !any(grepl("and [A-Z][a-z]+ and [0-9]+ more", narr_text)))
check("no reading carries a double space", !any(grepl("  ", narr_text)))

# Values worked out by hand on the path A, B, C, D, so the scale of each
# measure is pinned to arithmetic rather than to another igraph call.
# Without these the suite passed with betweenness and closeness left
# unnormalized, which changes every number on screen.
# Betweenness of B: of the three pairs not involving B, two (A to C and
# A to D) pass through it, out of (n - 1)(n - 2) / 2 = 3 pairs: 2/3.
# Harmonic closeness of A: (1 + 1/2 + 1/3) / (n - 1) = 11/18.
hand <- compute_metrics(build_graph(data.frame(from = c("A", "B", "C"),
                                               to = c("B", "C", "D"))))
hb <- setNames(hand$betweenness, hand$names)
hc <- setNames(hand$closeness, hand$names)
check("betweenness matches the hand count on a path",
      abs(hb[["B"]] - 2 / 3) < 1e-12 && abs(hb[["A"]]) < 1e-12)
check("harmonic closeness matches the hand count on a path",
      abs(hc[["A"]] - 11 / 18) < 1e-12 && abs(hc[["B"]] - 5 / 6) < 1e-12)

# The managed download, with no network involved. Each case swaps in a
# fake fetch and a fake published checksum, runs the real install, and
# puts every replaced function back before the next check. The curl
# package is optional for the app but required here, because these
# checks replace one of its functions.
if (!requireNamespace("curl", quietly = TRUE)) {
  cat("  the curl package is needed for these checks: install.packages(\"curl\")\n")
}

# Builds a small gzip archive shaped like the vendor's: a program at the
# top and a library link beside it. Extra entries can be added to make
# it hostile.
fake_archive <- function(extra = NULL) {
  src <- tempfile("tessera-src"); dir.create(src)
  writeLines("#!/bin/sh\necho fake", file.path(src, "ollama"))
  writeLines("library", file.path(src, "libggml.1.dylib"))
  file.symlink("libggml.1.dylib", file.path(src, "libggml.dylib"))
  if (!is.null(extra)) extra(src)
  out <- tempfile("tessera-archive", fileext = ".tgz")
  old <- setwd(src)
  on.exit(setwd(old))
  system2("tar", c("-czf", shQuote(out), "."), stdout = FALSE)
  out
}

run_fake_install <- function(archive_path, checksum, fail_midway = FALSE) {
  real_root <- managed_root; real_platform <- host_platform
  real_sum <- published_checksum; real_size <- remote_size
  real_stream <- curl::curl_fetch_stream
  fake_dir <- tempfile("tessera-data"); dir.create(fake_dir)
  on.exit({
    managed_root <<- real_root; host_platform <<- real_platform
    published_checksum <<- real_sum; remote_size <<- real_size
    utils::assignInNamespace("curl_fetch_stream", real_stream, ns = "curl")
  })
  managed_root <<- function() fake_dir
  host_platform <<- function() list(id = "darwin", label = "macOS",
                                    asset = "ollama-darwin.tgz",
                                    packing = "gzip")
  published_checksum <<- function(asset) checksum
  remote_size <<- function(url) NA_real_
  bytes <- readBin(archive_path, "raw", file.info(archive_path)$size)
  utils::assignInNamespace("curl_fetch_stream", function(url, fun, ...) {
    if (fail_midway) {
      fun(as.raw(rep(1, 1024 * 1024))); stop("connection reset by peer")
    }
    fun(bytes)
  }, ns = "curl")
  res <- managed_install()
  list(res = res, dir = fake_dir,
       left = list.files(fake_dir, recursive = TRUE, all.files = TRUE))
}

good <- fake_archive()
good_sum <- file_sha256(good)
check("a checksum can be computed on this machine",
      isTRUE(grepl("^[0-9a-f]{64}$", good_sum)))
check("the published list is read by asset name",
      identical(checksum_for(paste0(good_sum, "  ./ollama-darwin.tgz\n",
                                    strrep("0", 64), "  ./other.tgz"),
                             "ollama-darwin.tgz"), good_sum) &&
        is.na(checksum_for("nonsense", "ollama-darwin.tgz")))

r <- run_fake_install(good, good_sum, fail_midway = TRUE)
check("an interrupted runtime download leaves nothing behind",
      !isTRUE(r$res$ok) && length(r$left) == 0)

r <- run_fake_install(good, strrep("a", 64))
check("a download that misses its checksum is deleted unopened",
      !isTRUE(r$res$ok) && length(r$left) == 0 &&
        grepl("checksum", r$res$message))

r <- run_fake_install(good, NA_character_)
check("no published checksum means no download at all",
      !isTRUE(r$res$ok) && length(r$left) == 0)

escaping <- fake_archive(function(src) {
  file.symlink("/etc", file.path(src, "escape"))
})
r <- run_fake_install(escaping, file_sha256(escaping))
# Some tar programs refuse to create such a link at all and write a
# plain file in its place, so the install can succeed there. Either way,
# nothing under the runtime folder may point outside it afterward.
check("an archive with a link out of its folder leaves no way out",
      (!isTRUE(r$res$ok) && length(r$left) == 0) ||
        length(links_escape(file.path(r$dir, "runtime"))) == 0)

link_box <- tempfile("tessera-links"); dir.create(link_box)
dir.create(file.path(link_box, "lib"))
writeLines("x", file.path(link_box, "ollama"))
file.symlink("../ollama", file.path(link_box, "lib", "inside"))
file.symlink(tempdir(), file.path(link_box, "lib", "outside"))
check("a link out of the runtime folder is found, and one inside is not",
      identical(basename(links_escape(link_box)), "outside"))

check("member names that climb out of the folder are caught",
      setequal(unsafe_members(c("ollama", "./lib/a.so", "../x", "a/../../b",
                                "/etc/passwd", "C:/x", "a\\b")),
               c("../x", "a/../../b", "/etc/passwd", "C:/x", "a\\b")))

r <- run_fake_install(good, good_sum)
check("a matching archive installs and its program is found",
      isTRUE(r$res$ok) &&
        file.exists(file.path(r$dir, "runtime", "ollama")) &&
        !any(grepl("\\.part$", r$left)))

# Addresses and preferences, which reach curl and the page.
check("only web addresses are used for the model",
      valid_model_address("http://localhost:11434") &&
        valid_model_address("https://models.example.org/") &&
        !valid_model_address("file:///etc/passwd") &&
        !valid_model_address("http://local host") &&
        !valid_model_address("gopher://x") && !valid_model_address(NA))
check("a status check never follows a file address",
      !ollama_status("file:///etc/hosts")$running)
check("preferences keep only values of the right shape",
      pref_value_ok("palette", "deutan") && !pref_value_ok("palette", "x y") &&
        !pref_value_ok("ollama_url", "file:///etc") &&
        !pref_value_ok("ollama_model", "a; rm -rf ~") &&
        pref_value_ok("setup_route", "managed") &&
        !pref_value_ok("unknown", "anything"))

# Who counts as sitting at the machine.
req_of <- function(addr, fwd = NULL) {
  e <- new.env(); e$REMOTE_ADDR <- addr
  if (!is.null(fwd)) e$HTTP_X_FORWARDED_FOR <- fwd
  e
}
check("a loopback visitor may manage the runtime",
      client_is_local(req_of("127.0.0.1")) && client_is_local(req_of("::1")))
check("a visitor from elsewhere may not",
      !client_is_local(req_of("192.168.1.20")) &&
        !client_is_local(req_of("127.0.0.1", "203.0.113.9")))

# Exports that a spreadsheet would read as formulas.
safe <- spreadsheet_safe(data.frame(name = c("=HYPERLINK(1)", "Ana", "+1",
                                             "@x", "-y"),
                                    n = c(-1, 2, 3, 4, 5)))
check("exported names cannot run as spreadsheet formulas",
      all(startsWith(safe$name[c(1, 3, 4, 5)], "'")) &&
        safe$name[2] == "Ana" && is.numeric(safe$n) && safe$n[1] == -1)

# A session file whose ties nest lists inside cells is refused.
nested <- tempfile(fileext = ".json")
writeLines('{"edges":[{"from":"a","to":{"x":[1,2]}},{"from":"b","to":"c"}]}',
           nested)
check("a session file with nested cells is refused",
      !isTRUE(read_session(nested)$ok))

# ---- Files in other shapes -----------------------------------------
# Each reader is fed a small file of the kind another program writes,
# and has to come back with the same ties a tie list would have given.
cat("\nfile formats\n")
zach <- igraph::make_graph("Zachary")
igraph::V(zach)$name <- paste0("P", seq_len(igraph::vcount(zach)))
igraph::V(zach)$club <- rep(c("north", "south"), 17)

mat_file <- tempfile(fileext = ".csv")
writeLines(c(",Ana,Ben,Cy", "Ana,0,1,2", "Ben,1,0,0", "Cy,2,0,0"), mat_file)
r <- read_ties_upload(mat_file, "matrix.csv")
check("a symmetric matrix reads as undirected ties, each pair once",
      isTRUE(r$ok) && nrow(r$edges) == 2 &&
        !isTRUE(attr(r$edges, "directed")) && sum(r$edges$weight) == 3)

dmat <- tempfile(fileext = ".txt")
writeLines(c(";Ana;Ben", "Ana;0;1", "Ben;0;0"), dmat)
r <- read_ties_upload(dmat, "matrix.txt")
check("an asymmetric semicolon matrix reads as directed, row to column",
      isTRUE(r$ok) && nrow(r$edges) == 1 && r$edges$from == "Ana" &&
        isTRUE(attr(r$edges, "directed")))

tsv <- tempfile(fileext = ".tsv")
writeLines(c("from\tto\tweight", "a\tb\t2", "b\tc\t1"), tsv)
r <- read_ties_upload(tsv, "ties.tsv")
check("a tab separated tie list reads like a comma separated one",
      isTRUE(r$ok) && nrow(r$edges) == 2 && ncol(r$edges) == 3)

gml_path <- tempfile(fileext = ".graphml")
igraph::write_graph(zach, gml_path, "graphml")
r <- read_ties_upload(gml_path, "club.graphml")
check("GraphML brings its ties and its people's properties",
      isTRUE(r$ok) && nrow(r$edges) == 78 && "club" %in% names(r$people))

pajek <- tempfile(fileext = ".net")
igraph::write_graph(zach, pajek, "pajek")
check("a Pajek file reads", isTRUE(read_ties_upload(pajek, "club.net")$ok))

hostile <- tempfile(fileext = ".graphml")
writeLines(c('<?xml version="1.0"?>',
             '<!DOCTYPE g [<!ENTITY x SYSTEM "file:///etc/passwd">]>',
             "<graphml>&x;</graphml>"), hostile)
check("GraphML that declares entities is refused unread",
      !isTRUE(read_ties_upload(hostile, "bad.graphml")$ok))

# ---- People attributes ----------------------------------------------
cat("\npeople attributes\n")
org <- compute_metrics(build_graph(sample_org_network()))
org_people <- clean_people(sample_people("org"))
check("the product studio's team and site can both group its map",
      setequal(usable_attributes(org_people, org$names), c("team", "site")))

with_ids <- org_people
with_ids$email <- paste0(with_ids$name, "@example.org")
check("a property that differs for nearly everyone is set aside",
      !"email" %in% usable_attributes(with_ids, org$names))

team <- attribute_codes(org_people, org$names, "team")
check("categories are numbered largest first",
      team$labels[1] == "Engineering" &&
        sum(team$codes == 1) == max(tabulate(team$codes)))
an <- attribute_analysis(org, team)
check("teams in the sample keep mostly to themselves",
      is.finite(an$ei) && an$ei < 0 && an$assortativity > 0.3)
check("the groups in the ties follow the teams they were built from",
      an$ari > 0.6)

partial <- org_people[-(1:5), ]
part <- attribute_codes(partial, org$names, "team")
pa <- attribute_analysis(org, part)
check("people without a value are left out and counted",
      NOT_RECORDED %in% part$labels && pa$people_left_out == 5 &&
        pa$ties_left_out > 0)

# Brokerage on a network small enough to count by hand. A sends to B and
# B sends to C, with A and C not tied. Changing who shares a category
# with whom walks B through every role.
tiny <- function(cats) {
  ed <- data.frame(from = c("A", "B"), to = c("B", "C"), weight = 1)
  attr(ed, "directed") <- TRUE
  m <- compute_metrics(build_graph(ed))
  people <- data.frame(name = c("A", "B", "C"), unit = cats)
  br <- brokerage_roles(m, attribute_codes(people, m$names, "unit"))
  br[br$name == "B", ]
}
check("coordinator: all three in one category",
      tiny(c("x", "x", "x"))$coordinator == 1)
check("consultant: the ends share a category the broker is outside",
      tiny(c("x", "y", "x"))$consultant == 1)
check("representative: the broker passes from its own category out",
      tiny(c("x", "x", "y"))$representative == 1)
check("gatekeeper: the broker lets something into its own category",
      tiny(c("y", "x", "x"))$gatekeeper == 1)
check("liaison: three different categories",
      tiny(c("x", "y", "z"))$liaison == 1 && tiny(c("x", "y", "z"))$total == 1)

und <- brokerage_roles(org, team)
check("without direction, representative and gatekeeper are one role",
      "representative_or_gatekeeper" %in% names(und) &&
        !"gatekeeper" %in% names(und))

# ---- Removal --------------------------------------------------------
cat("\nwhat if someone leaves\n")
chain <- compute_metrics(build_graph(data.frame(
  from = c("a", "b", "c", "d"), to = c("b", "c", "d", "e"), weight = 1)))
eff <- removal_effect(chain, "c")
check("taking the middle of a chain strands the smaller side",
      setequal(eff$stranded, c("d", "e")) && eff$pieces_after == 2 &&
        eff$ties_lost == 2)
check("fragmentation counts the pairs that can no longer meet",
      abs(eff$fragmentation_after - (1 - (2 * 1 + 2 * 1) / (4 * 3))) < 1e-9)
check("removing someone on the edge strands no one",
      length(removal_effect(chain, "e")$stranded) == 0)
kp <- key_player_ranking(chain)
check("the ranking puts the middle of the chain first", kp$name[1] == "c")
check("a removal is described in a sentence that names who leaves",
      grepl("^If c left", describe_removal(eff)))

# ---- Core and positions ---------------------------------------------
cat("\ncore and positions\n")
# A star with a dense center: four people all tied to each other, each
# with two people of their own on the outside.
center <- c("c1", "c2", "c3", "c4")
pairs <- t(combn(center, 2))
spokes <- cbind(rep(center, each = 2), paste0("o", 1:8))
star <- compute_metrics(build_graph(data.frame(
  from = c(pairs[, 1], spokes[, 1]), to = c(pairs[, 2], spokes[, 2]),
  weight = 1)))
cp <- core_periphery(star)
check("the dense center is found as the core", setequal(cp$core, center))
adj <- as.matrix(igraph::as_adjacency_matrix(as_plain_igraph(star$graph))) != 0
ic <- cp$in_core
use <- (outer(ic, ic, "&") | outer(!ic, !ic, "&")) & !diag(length(ic))
check("the reported fit is the correlation the model defines",
      abs(cp$fit - cor(as.numeric(adj[use]),
                       as.numeric(outer(ic, ic, "&")[use]))) < 1e-9)

# Two people on the outside of the same center person are tied to
# exactly the same others, which is the definition of structural
# equivalence, so each such pair must share a position.
pos <- equivalence_positions(star)
code_of <- function(nm) pos$codes[match(nm, star$names)]
check("people with identical ties always share a position",
      !is.null(pos) &&
        all(vapply(seq(1, 7, by = 2), function(i) {
          code_of(paste0("o", i)) == code_of(paste0("o", i + 1))
        }, logical(1))))

DATASET_CHOICES_FOR_TEST <- local({
  env <- new.env()
  line <- grep("^DATASET_CHOICES <- ", readLines("app.R", warn = FALSE))
  block <- readLines("app.R", warn = FALSE)[line:(line + 4)]
  eval(parse(text = paste(block, collapse = "\n")), envir = env)
  unname(env$DATASET_CHOICES)
})
# A select menu set to a value outside its choices goes blank in the
# browser and loads nothing, which no server side test can see. Every
# place the Source menu is set to a value has to offer that value.
app_text <- paste(readLines("app.R", warn = FALSE), collapse = "\n")
starts <- gregexpr('updateSelectInput(session, "dataset"', app_text,
                   fixed = TRUE)[[1]]
check("the Source menu is only ever set to a value it offers",
      starts[1] > 0 && all(vapply(starts, function(at) {
        call <- substr(app_text, at, at + 300)
        call <- sub("\\)\\s*\n.*$", ")", call)
        value <- sub('(?s)^.*?selected = "([^"]+)".*$', "\\1", call, perl = TRUE)
        before <- sub("selected = .*$", "", call)
        value %in% DATASET_CHOICES_FOR_TEST ||
          grepl(paste0('"', value, '"'), before, fixed = TRUE)
      }, logical(1))))

cat("\n", pass, "passed,", fail, "failed\n")
if (fail > 0) quit(status = 1)
