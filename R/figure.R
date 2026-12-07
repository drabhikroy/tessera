# figure.R
# The downloadable figure, built with ggraph. It mirrors the map on
# screen: the same layout seed, the same shape per group, the same
# palette family, and the same dashed ring on single points of failure,
# so the export never contradicts what the reader saw.
#
# Copyright Abhik Roy. Released under the PolyForm Noncommercial
# License 1.0.0. See LICENSE.md.

suppressPackageStartupMessages({
  library(ggraph)
  library(ggplot2)
  library(dplyr)
})

# Palettes match the light mode blocks in www/styles.css, since the
# exported figure sits on a white ground whatever mode the app is
# in. A test compares these values against the stylesheet on every run,
# so the two cannot drift apart without the run failing.
figure_palettes <- list(
  standard = c("#ca8700", "#3b9ed1", "#009e73", "#9d9900",
               "#0072b2", "#d55e00", "#cc79a7", "#8e8b88",
               "#7a8794", "#2b8f7a", "#7b4fa8", "#7a5232"),
  deutan   = c("#ca8700", "#259fd5", "#9d9909", "#0f5598",
               "#9c85ed", "#9c6a00", "#224560", "#78746b",
               "#585349", "#315084", "#a7944e", "#756ebf"),
  protan   = c("#ae6a00", "#277caf", "#959231", "#00366e",
               "#8c69bf", "#7a5510", "#153a42", "#808892",
               "#5f646d", "#16375c", "#827134", "#554785"),
  tritan   = c("#e4643b", "#69a08a", "#e07483", "#9d1831",
               "#146b5c", "#b98a7e", "#888e8e", "#a59091",
               "#5c5c5c", "#b13452", "#3c9f8b", "#ce816d"),
  mono     = c("#141414", "#353535", "#4e4e4e", "#676767",
               "#1e1e1e", "#414141", "#5a5a5a", "#838383",
               "#919191", "#030303", "#2a2a2a", "#757575")
)

# ggplot2 offers five fillable point shapes: circle, square, diamond,
# triangle, and inverted triangle. They cycle across the twelve colors,
# which separates sixty groups in print. Shape carries identity
# alongside color in every palette, monochrome included.
figure_shapes <- c(21, 22, 23, 24, 25)

# The sizes a figure is offered at. Journal columns run close to these
# across the major publishers, and a figure exported at the width it
# will be printed keeps its text at the size it was set, where one
# scaled down from a large export does not.
FIGURE_WIDTHS <- c("Single column (3.5 in)" = 3.5,
                   "One and a half columns (5.5 in)" = 5.5,
                   "Double column (7 in)" = 7,
                   "Slide or poster (10 in)" = 10)
FIGURE_FORMATS <- c("PNG" = "png", "SVG" = "svg", "PDF" = "pdf")

# `grouping`, when given, colors the figure by that grouping instead of
# the groups found in the ties, with its own names in the key, so the
# figure matches the map whatever the map is colored by.
network_figure <- function(payload, palette = "standard",
                           title = "Network map", grouping = NULL,
                           width = 9) {
  nodes <- payload$nodes
  legend_title <- "Group"
  if (!is.null(grouping) && length(grouping$codes) == nrow(nodes)) {
    nodes$group <- factor(grouping$labels[grouping$codes],
                          levels = grouping$labels)
    legend_title <- tools::toTitleCase(grouping$property)
  } else {
    nodes$group <- factor(nodes$group)
  }
  # Everything that is a size in points is scaled with the width, so a
  # single column figure is not a double column figure with tiny text.
  scale <- max(0.55, min(1.15, width / 9))
  # How many categories fit across the figure, so a long key wraps into
  # rows instead of overflowing.
  key_columns <- max(2, min(6, floor(width / 1.6)))
  # Edge endpoints are stored as node ids, and graph_payload numbers
  # nodes by row, so an id indexes the node table directly.
  edges <- payload$edges |>
    mutate(
      x    = nodes$x[from],  y    = nodes$y[from],
      xend = nodes$x[to],    yend = nodes$y[to]
    )
  n_groups <- nlevels(nodes$group)
  fills <- rep(figure_palettes[[palette]], length.out = max(n_groups, 1))

  fig <- ggplot() +
    geom_segment(
      data = edges,
      aes(x = x, y = y, xend = xend, yend = yend, linewidth = weight),
      color = "#7d8b98", alpha = 0.5
    ) +
    scale_linewidth(range = c(0.25, 1.1) * scale, guide = "none") +
    # An open ring marks fragility so the warning survives any palette.
    # Point shapes cannot dash, so the ring is a fixed larger circle
    # rather than the dashed ring the screen uses.
    geom_point(
      data = nodes |> filter(is_cut),
      aes(x = x, y = y),
      size = 9 * scale, shape = 21, fill = NA, color = "#17222d",
      stroke = 1.1 * scale,
      show.legend = FALSE
    ) +
    geom_point(
      data = nodes,
      aes(x = x, y = y, fill = group, shape = group, size = degree),
      color = "#17222d", stroke = 0.5 * scale
    ) +
    geom_text(
      data = nodes,
      aes(x = x, y = y, label = label),
      size = 2.6 * scale, vjust = -1.6, color = "#17222d",
      check_overlap = TRUE
    ) +
    scale_fill_manual(values = fills[seq_len(n_groups)], name = legend_title,
                      guide = guide_legend(ncol = key_columns)) +
    scale_shape_manual(values = rep(figure_shapes, length.out = n_groups),
                       name = legend_title,
                       guide = guide_legend(ncol = key_columns)) +
    scale_size(range = c(2, 7) * scale, name = "Direct ties") +
    coord_equal(xlim = c(-0.05, 1.05), ylim = c(-0.05, 1.08)) +
    labs(
      title = title,
      caption = paste("Open rings mark single points of failure.",
                      "Node size shows direct ties.")
    ) +
    theme_void(base_size = 11 * scale) +
    theme(
      plot.title = element_text(face = "bold", hjust = 0.5,
                                margin = margin(b = 6)),
      plot.caption = element_text(color = "#465562", hjust = 0.5,
                                  margin = margin(t = 8)),
      legend.position = "bottom",
      # The two keys stack rather than sit side by side, since at a
      # single column width side by side runs off both edges.
      legend.box = "vertical",
      legend.box.just = "center",
      legend.key.size = grid::unit(14 * scale, "pt"),
      legend.spacing.y = grid::unit(2 * scale, "pt"),
      plot.margin = margin(12, 12, 10, 12),
      plot.background = element_rect(fill = "#ffffff", color = NA)
    )
  # The key needs room of its own under the map, and how much depends on
  # how many rows it wraps to, so the figure carries that for the saver.
  attr(fig, "key_rows") <- ceiling(n_groups / key_columns)
  fig
}

# Writes the figure in the chosen format at the chosen width. The height
# follows the width so the map keeps the proportions it has on screen,
# with room underneath for the key. SVG and PDF keep the text as text,
# so a journal's production team can set it in the house face.
save_figure <- function(path, fig, format = "png", width = 9) {
  rows <- attr(fig, "key_rows")
  if (is.null(rows)) rows <- 1
  scale <- max(0.55, min(1.15, width / 9))
  height <- width * 0.85 + (0.9 + 0.24 * rows) * scale
  if (identical(format, "svg")) {
    device <- if (requireNamespace("svglite", quietly = TRUE)) {
      svglite::svglite
    } else {
      grDevices::svg
    }
    ggplot2::ggsave(path, fig, device = device, width = width,
                    height = height, bg = "white")
  } else if (identical(format, "pdf")) {
    device <- if (isTRUE(capabilities("cairo"))) grDevices::cairo_pdf else grDevices::pdf
    ggplot2::ggsave(path, fig, device = device, width = width,
                    height = height, bg = "white")
  } else {
    ggplot2::ggsave(path, fig, device = "png", width = width,
                    height = height, dpi = 300, bg = "white")
  }
  invisible(path)
}
