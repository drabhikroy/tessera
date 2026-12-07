## Tessera {{VERSION}}

A free R Shiny app for social network analysis. Classical, transparent
methods turn a list of ties between people into an interactive map, with
plain language readings for general users and full statistics for
researchers. Everything runs on your own machine.

### Highlights

- Four screens behind one loaded network. Overview says what the app
  does before anything is loaded. Explore holds the map, a reading panel
  that explains it in plain sentences, and the people table. Research
  holds extended centralities, five community detection algorithms,
  global diagnostics, the dyad and triad census, core and periphery,
  structural equivalence positions, and a runnable script in igraph or
  tidygraph. Statistics compares the network against random networks
  under two null models.
- Bring a tie list, a who by whom matrix, or a GraphML, GML, or Pajek
  file. Add a file describing your people, such as team, site, or role,
  to color the map by it, see how much each team keeps to itself, and
  count the Gould and Fernandez brokerage roles between teams.
- Ask what happens if someone leaves. The map shows who would be cut
  off, the panel says what the network would lose, and the Research tab
  ranks everyone by how much their departure would fragment it.
- Publication figures as PNG, SVG, or PDF at journal column widths, in
  the palette and coloring on screen.
- Twelve shapes crossed with three fill variants across twelve colors,
  thirty six groups told apart by shape before color, across five color
  settings including separate deuteranopia and protanopia palettes and a
  monochrome mode. Every color in all ten theme and palette states is
  measured against WCAG 2.2 AA by a test that fails the build.
- A hand built SVG map: draggable people whose ties follow, keyboard
  reachable with spoken descriptions, and a full screen view with the
  reading panel floating beside it.
- An optional local model, running on your own machine through Ollama,
  that rewords the computed readings. It never produces a number, and
  nothing else in the app depends on one.
- A walkthrough on first launch, available again from Help.

### Installation

Download the source below, or clone the repository, then run:

```
shiny::runApp("tessera")
```

Requires R 4.1 or later with shiny, bslib, igraph, tidygraph, ggraph,
ggplot2, dplyr, tidyr, purrr, tibble, readr, jsonlite, and cluster. curl
is needed only for the optional local model connection, and svglite
gives the best SVG figures.

### License

PolyForm Noncommercial License 1.0.0. Copyright 2026 Abhik Roy.
