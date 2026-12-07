# formats.R
# Reading the files people bring. A tie list can arrive as a comma, tab,
# or semicolon separated table, as a square matrix of who is tied to
# whom, or as a network file written by another program (GraphML, GML,
# or Pajek). Every route ends in the same place: an edge table, plus a
# table of people when the file carried one.
#
# Copyright Abhik Roy. Released under the PolyForm Noncommercial
# License 1.0.0. See LICENSE.md.
#
# Every reader returns a list with ok and message rather than raising,
# because the screen that called it has to say something either way, and
# what it says should be about the file rather than about the parser.

suppressPackageStartupMessages({
  library(readr)
  library(tibble)
})

# The extensions each route answers to. Anything else is read as a
# table, which is what most files turn out to be whatever they are named.
NETWORK_FORMATS <- c(graphml = "graphml", gml = "gml", net = "pajek",
                     paj = "pajek")
TABLE_EXTENSIONS <- c("csv", "tsv", "tab", "txt")
UPLOAD_ACCEPT <- paste0(".", c(TABLE_EXTENSIONS, names(NETWORK_FORMATS)))

# The largest network file read. Beyond this a file is more likely to be
# the wrong file than a network, and parsing it would hold the session.
NETWORK_FILE_LIMIT <- 20 * 1024^2

file_extension <- function(name) {
  if (is.null(name) || length(name) != 1 || is.na(name)) return("")
  if (!grepl(".", basename(name), fixed = TRUE)) return("")
  tolower(sub("^.*\\.", "", basename(name)))
}

# Which character separates the columns. The first lines are counted for
# each candidate and the one that splits every line into the same number
# of pieces, more than one, wins. A comma is the tie breaker because it
# is what a spreadsheet writes by default.
sniff_delimiter <- function(lines) {
  lines <- lines[nzchar(trimws(lines))]
  if (length(lines) == 0) return(",")
  lines <- utils::head(lines, 20)
  candidates <- c(",", "\t", ";", "|")
  scores <- vapply(candidates, function(d) {
    counts <- lengths(regmatches(lines, gregexpr(d, lines, fixed = TRUE)))
    if (all(counts == counts[1]) && counts[1] > 0) counts[1] else 0
  }, numeric(1))
  if (all(scores == 0)) return(",")
  candidates[which.max(scores)]
}

read_table_file <- function(path) {
  lines <- tryCatch(readLines(path, n = 20, warn = FALSE),
                    error = function(e) character(0))
  delim <- sniff_delimiter(lines)
  # A matrix export leaves its corner cell blank, and readr announces
  # the name it gives that column. The announcement goes to the console
  # of whoever started the app, where it reads as a fault, so it is held.
  out <- tryCatch(suppressMessages(
    readr::read_delim(path, delim = delim, show_col_types = FALSE,
                      progress = FALSE, trim_ws = TRUE)),
    error = function(e) NULL)
  if (is.null(out)) return(NULL)
  as.data.frame(out, stringsAsFactors = FALSE, check.names = FALSE)
}

# A table is a matrix when its column headings, after the first, are the
# same people as the first column, in any order, and every other cell is
# a number. That is the shape UCINET, Excel, and most survey tools write
# when they export who is tied to whom.
looks_like_matrix <- function(df) {
  if (is.null(df) || nrow(df) < 2 || ncol(df) != nrow(df) + 1) return(FALSE)
  rows <- trimws(as.character(df[[1]]))
  cols <- trimws(names(df)[-1])
  if (anyDuplicated(rows) || !setequal(rows, cols)) return(FALSE)
  cells <- suppressWarnings(as.matrix(sapply(df[-1], as.numeric)))
  !anyNA(cells)
}

# Turns a who-by-whom matrix into a tie list. A matrix that equals its
# own transpose describes ties without direction, so each pair is read
# once from the upper triangle. Any other matrix has direction, read
# from row to column. Zero means no tie, and any other number is the
# strength of the tie.
matrix_to_edges <- function(df) {
  rows <- trimws(as.character(df[[1]]))
  cols <- trimws(names(df)[-1])
  cells <- suppressWarnings(as.matrix(sapply(df[-1], as.numeric)))
  cells <- cells[, match(rows, cols), drop = FALSE]
  diag(cells) <- 0
  symmetric <- isTRUE(all.equal(cells, t(cells), check.attributes = FALSE))
  keep <- if (symmetric) {
    which(cells != 0 & upper.tri(cells), arr.ind = TRUE)
  } else {
    which(cells != 0, arr.ind = TRUE)
  }
  edges <- data.frame(from = rows[keep[, 1]], to = rows[keep[, 2]],
                      weight = abs(cells[keep]), stringsAsFactors = FALSE)
  if (!symmetric) attr(edges, "directed") <- TRUE
  edges
}

# GraphML is XML, and XML can declare entities that reach out to other
# files or expand without end. A network has no use for either, so a
# file that declares any is refused before it reaches the parser.
xml_declares_entities <- function(path) {
  head <- tryCatch(readChar(path, min(file.size(path), 65536), useBytes = TRUE),
                   error = function(e) "")
  grepl("<!DOCTYPE|<!ENTITY", head, ignore.case = TRUE, useBytes = TRUE)
}

# The people in a network file, with whatever the file says about them.
# The first column is the name the ties use. Columns igraph adds for
# drawing (coordinates, colors, sizes) are left out, since they describe
# the old picture rather than the people.
network_people <- function(g, names) {
  drawing <- c("name", "id", "x", "y", "z", "color", "size",
                "shape", "label.color", "frame.color", "r", "g", "b")
  keep <- setdiff(igraph::vertex_attr_names(g), drawing)
  if (length(keep) == 0) return(NULL)
  people <- data.frame(name = names, stringsAsFactors = FALSE)
  for (a in keep) {
    value <- igraph::vertex_attr(g, a)
    if (is.atomic(value) && length(value) == length(names)) {
      people[[a]] <- value
    }
  }
  if (ncol(people) < 2) NULL else people
}

read_network_file <- function(path, format) {
  if (file.size(path) > NETWORK_FILE_LIMIT) {
    return(list(ok = FALSE, message = paste(
      "That network file is larger than 20 MB, which is more than this",
      "app can lay out on screen. Try a tie list of the part you need.")))
  }
  if (format %in% c("graphml", "gml") && xml_declares_entities(path)) {
    return(list(ok = FALSE, message = paste(
      "That file declares its own document type or entities, which a",
      "network file never needs, so it was not opened.")))
  }
  g <- tryCatch(suppressWarnings(igraph::read_graph(path, format = format)),
                error = function(e) NULL)
  if (is.null(g)) {
    return(list(ok = FALSE, message = paste(
      "That file could not be read as", toupper(format), "network.",
      "It may be a different format with the same ending.")))
  }
  if (igraph::ecount(g) == 0) {
    return(list(ok = FALSE, message = "That network file holds no ties."))
  }
  # The name a person goes by: the name attribute when the file has one,
  # then the label, then the position. Pajek files carry the label as
  # the name already.
  vnames <- igraph::vertex_attr(g, "name")
  if (is.null(vnames)) vnames <- igraph::vertex_attr(g, "label")
  if (is.null(vnames)) vnames <- as.character(seq_len(igraph::vcount(g)))
  vnames <- trimws(as.character(vnames))
  if (anyDuplicated(vnames) || any(!nzchar(vnames))) {
    vnames <- make.unique(ifelse(nzchar(vnames), vnames, "Person"), sep = " ")
  }
  ends <- igraph::ends(g, igraph::E(g), names = FALSE)
  weight <- igraph::edge_attr(g, "weight")
  edges <- data.frame(from = vnames[ends[, 1]], to = vnames[ends[, 2]],
                      weight = if (is.null(weight)) 1 else as.numeric(weight),
                      stringsAsFactors = FALSE)
  if (igraph::is_directed(g)) attr(edges, "directed") <- TRUE
  list(ok = TRUE, edges = edges, people = network_people(g, vnames),
       kind = toupper(format),
       message = paste("Read", igraph::vcount(g), "people and",
                       igraph::ecount(g), "ties from the",
                       toupper(format), "file."))
}

# One entry point for the tie upload. The original file name decides the
# route, since Shiny stores the upload under a temporary name that has
# lost its extension.
read_ties_upload <- function(path, original_name) {
  ext <- file_extension(original_name)
  if (ext %in% names(NETWORK_FORMATS)) {
    return(read_network_file(path, NETWORK_FORMATS[[ext]]))
  }
  df <- read_table_file(path)
  if (is.null(df) || ncol(df) < 2) {
    return(list(ok = FALSE, message = paste(
      "That file could not be read. It needs at least two columns: who",
      "the tie is from and who it is to.")))
  }
  if (looks_like_matrix(df)) {
    edges <- matrix_to_edges(df)
    if (nrow(edges) == 0) {
      return(list(ok = FALSE, message = "That matrix holds no ties."))
    }
    return(list(ok = TRUE, edges = edges, people = NULL, kind = "matrix",
                message = paste("Read a matrix of", nrow(df), "people",
                                if (isTRUE(attr(edges, "directed"))) {
                                  "with direction, row to column."
                                } else {
                                  "without direction."
                                })))
  }
  list(ok = TRUE, edges = df, people = NULL, kind = "table", message = NULL)
}
