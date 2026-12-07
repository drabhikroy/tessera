# Tessera

[![License](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-blue)](LICENSE.md)
[![Shiny](https://img.shields.io/badge/Shiny-R-276DC3?logo=r&logoColor=white)](#requirements)
[![Release](https://img.shields.io/github/v/release/drabhikroy/tessera)](https://github.com/drabhikroy/tessera/releases/latest)

Tessera is a social network analysis dashboard written in R and Shiny.
It helps researchers and analysts explore patterns of relationships,
such as who connects to whom, which groups form, and which people occupy
important positions in a network.

The app takes a list of connections between people, calculates common
network measures, and explains what those measures mean in plain
English. Everything runs on your computer. No account is required, no
outside server is used, and no data leave your machine.

![The Explore tab showing a customer referral network of forty people
in eight groups, each group with its own color and shape, beside the
reading panel giving the network's size, its groups, and the people who
hold it together.](docs/screenshot-operator.png)

## What it does

Tessera is four tabs over one loaded network:

- **Overview** explains what the app does, shows a worked example, and
  gives the shape of the file it expects, before or after data is loaded
- **Explore** is a no-code view: interactive network map, plain-language
  reading panel, people table, and group and relationship exploration.
  The map offers every layout that suits the network (force, stress,
  Kamada Kawai, groups apart, rings by connections, circle, backbone,
  tree, and layers by direction) and opens in the one that reads best,
  chosen by the network's shape and by measuring crossings, distance
  fit, group separation, and crowding
- **Research** holds detailed statistics for readers who want to inspect the
  analysis: extended centralities (degree, strength, betweenness, harmonic
  closeness, eigenvector, PageRank, HITS), community detection (Louvain,
  Leiden, Walktrap, fast greedy, Girvan-Newman), global diagnostics
  (density, transitivity, reciprocity, components, diameter, mean
  distance, mean degree), dyad and triad census, core and periphery,
  structural equivalence positions, a ranking of whose departure would
  fragment the network most, a comparison of every map layout, and a runnable igraph or tidygraph script
  that reproduces the analysis outside the app and draws every view of
  the map in either dialect
- **Statistics** tests whether what the other tabs describe is more
  than network size and density alone would produce, using conditional
  uniform graph tests and a permutation test for group crossing (see
  [How it works](#how-it-works))

Across the tabs:

- **People attributes.** A second file describing each person, such as
  team, site, or role, lets the map be colored by any of its columns,
  reports how much each category keeps to itself and how closely the
  groups in the ties follow it, and counts the Gould and Fernandez
  brokerage roles between categories
- **What if someone leaves.** Take one or more people out and see who
  would be cut off, how many pairs could no longer reach each other, and
  how much longer routes would become
- **Files from other programs.** Tab or semicolon separated tie lists,
  who by whom matrices, and GraphML, GML, and Pajek network files
- **Publication figures** as PNG, SVG, or PDF at journal column widths

All four tabs use the same loaded network, so moving between them does
not require reloading data.

Every table, including people and statistics results, opens with a
search box, sortable headings, and paging.

## Requirements

Tessera requires R 4.1 or later.

Install the required packages:

```r
install.packages(c(
  "shiny", "bslib", "igraph", "tidygraph", "ggraph", "ggplot2",
  "dplyr", "tidyr", "purrr", "tibble", "readr", "jsonlite", "cluster",
  "graphlayouts", "later"
))

# Optional, only for the local model connection
install.packages("curl")

# Optional, for the best SVG figures
install.packages("svglite")

# Optional, adds the backbone layout for dense networks
install.packages("oaqc")
```

## Install

From the project folder:

```r
shiny::runApp("path/to/tessera")
```

The app opens ready for your own data, with a walkthrough on first
launch and four built-in samples available.

## Using Tessera

![The Overview tab: a short welcome with buttons to try a sample
network or load a file, three numbered steps from a list of ties to a
map and its reading, and a worked example of seven people with the
sentence Tessera would write about them.](docs/screenshot-overview.png)

A typical workflow:

1. Upload a network file containing connections between people.
2. Optionally add a people file describing who each person is.
3. Explore the network map and identify groups or important
   connections, coloring it by the groups in the ties, by core and
   periphery, by position, or by any column of the people file.
4. Review the plain-language reading panel.
5. Choose a person and ask what would happen if they left.
6. Open the Research tab for detailed network statistics.
7. Export a figure, the tables, or an R script that reproduces the
   analysis.

### Saving your work

The Save control beside the network menu writes a session file holding
the ties themselves along with how you were looking at them: the sizing
measure, the labels, the sort order, the tie strength filter, the color
setting, the community algorithm, what the map is colored by, anyone
taken out in a what if, the people file if there is one, and any
selected person. Resume reads one back. The file is plain JSON, so it can be opened in any editor, and
it carries its own copy of the ties, which means resuming does not
depend on the original spreadsheet still being where it was.

Settings that belong to the machine rather than to the work, meaning the
model address, the model name, the color setting, and the setup route,
are kept separately in the configuration directory R provides. They are
not part of a session file and follow you across sessions without one.

## Your data

Provide a CSV with two or three columns:

- `from`: the person or entity where a connection starts
- `to`: the person or entity where a connection ends
- `weight`: an optional value representing tie strength

Example:

```csv
from,to,weight
Maya,Tom,3
Tom,Ines,1
Ines,Maya,2
```

A sample file is available at:

```text
data/sample_ties.csv
```

The same ties can arrive tab or semicolon separated, or as a who by whom
matrix with the names down the first column and across the top, the
shape UCINET and spreadsheets export. A matrix that mirrors itself is
read without direction, and any other matrix is read from row to column.
GraphML, GML, and Pajek (`.net`) files from other programs are read too,
up to 20 MB.

### People file

Optional. One row per person, with the name exactly as the tie list
writes it in the first column and anything you know about the person in
the rest:

```csv
name,team,site
Maya,Design,Studio
Tom,Sales,Remote
Ines,Sales,Studio
```

A column can group the map when it takes between two and thirty five
values among the people in the network. A column with a different value
for nearly everyone, such as an email address, is set aside. People the
file does not describe are shown as Not recorded and left out of the
measures that compare categories. Properties recorded inside a GraphML
or GML file are used the same way.

## Local model

The local model is optional.

All network calculations are performed using classical graph analysis
methods through tidygraph and igraph. The plain-language reading works
without a model.

When a local Ollama server is running, the Restate button can rewrite
the computed summary. The model receives the calculated information and
helps improve wording rather than generating new findings.

The division of work is intentional:

- Network methods produce the statistics.
- The local model is used only to improve phrasing.

The Local models guide inside the app explains setup, model choices,
download sizes, memory requirements, and tradeoffs.

### Setting up a model

The Local models screen offers two routes and does not choose for you.

Guided detects what is on the machine, says what is missing, and hands
over the one command that installs it. Tessera runs nothing on your
behalf in this route.

Managed downloads the Ollama release into a folder belonging to this app
and runs it from there, keeping its models in the same folder. Nothing
is installed into the system, and deleting that folder undoes all of
it. The download, about 200 MB on macOS and 1.7 GB on Linux, is checked
against the SHA-256 checksum the vendor publishes with the release
before it is opened, and a mismatch installs nothing. The Linux archive
is zstd compressed, so the `zstd` program needs to be present. Windows
is offered the guided route.

Either way, once a runtime exists, models can be downloaded from inside
the app. A separate control checks the machine, after saying what it
will read, and marks each model in the catalog as comfortable,
workable, or too large for the memory it found.

## Accessibility

Tessera is built so network patterns stay readable across different
visual settings, and the claims below are measured rather than asserted.

- Dark and light modes
- Five color settings: standard, deuteranopia, protanopia, tritanopia,
  and monochrome
- Shape and fill variant carry group identity before color does, which
  is why the monochrome setting works at all
- Keyboard navigation for every person on the map
- Spoken descriptions for people on the map
- Reduced motion support

Two theme modes crossed with five color settings make ten states.
`tests/palette_test.mjs` resolves each one from the stylesheet the way a
browser would and measures every token in it: text at 4.5 to 1 against
the surface behind it, interface parts and graphical objects at 3 to 1,
and every pair of group colors against a separation floor after the
color vision simulation that palette is built for. The suite fails the
build rather than warning, and it also compares the exported figure's
copy of the palettes against the stylesheet, so the two cannot drift.

The check is a test rather than a comment because a comment cannot fail
when a color changes.

## How it works

The interactive map lets you explore relationships directly.

Every layout that suits the network is computed when it loads, so
switching between them happens in the browser at once rather than
waiting on the server. The shape of the network rules some choices in or
out: a tree is drawn as a tree, and ties that all run one way are drawn
in layers. The rest are scored on four things that decide how readable
a network drawing is: how many ties cross, how closely distances on the
map follow the steps between people, how cleanly the groups separate,
and how many people sit on top of someone else. The lowest combined
score opens first, and the Research tab shows the whole comparison, on
request for a network of more than three hundred people.

![The Map layouts card on the Research tab, naming Kamada Kawai as the
recommendation for a product studio of fifty eight people and comparing
six layouts on crossings per tie, distance error, group separation,
crowding, and the combined score.](docs/screenshot-layouts.png)

Nodes can be dragged, and with springs on, which is the default, the
people tied to a dragged person follow on springs and the pull fades a
few ties out. Let go and the person stays where they were dropped while
everyone else springs back into place and comes to rest. Only the people
actually moving are computed and redrawn, so a drag costs about the same
on five thousand people as on fifty. The springs control on the map turns
this off, and it starts off for anyone who has asked their system for
reduced motion. The map pans by dragging empty space, and a flick keeps
it gliding to a stop. The view adjusts when the network loads, and
full-screen mode provides more space for exploration.

A live layout can be switched on from the map controls. It hands the
arrangement to a force simulation, so a node pulled out of a knot takes
what it is attached to with it; a node being held is pinned rather than
merely moved, so the people around it follow the hand rather than
pulling back. Double press a person, or press P with them focused, to
pin them in place for good, and press again to release. A spacing
control cycles through three distances for a map that came out too
dense to read or too sparse to see. One control returns the map to the
layout the server computed, which knows about the communities and
separates overlapping people in a way a few hundred frames of physics
will not find. Past about 800 people there is no room left at that
spacing, so the separation step is skipped rather than left to spend
seconds failing at it.

The forces are scaled by a temperature that falls each frame, so the
map arranges itself and then stops. Friction alone does not settle a
network: the leftover pull between a spring and a repulsion that never
both get their way keeps nodes shuffling by a pixel indefinitely, which
is what reads as jitter.

The simulation uses the Barnes and Hut approximation, so the repulsion
term costs people times the log of people rather than one calculation
per pair. The physics is not what limits this: at five thousand people
a frame of forces costs about fourteen milliseconds, which fits inside a
frame. What does not keep up at that size is writing several thousand
positions back into the document, so the control measures the machine it
is running on and switches itself off above the size where a redraw
stops fitting, with the reason stated on the control rather than left
for the reader to work out.

Groups remain readable across different visual settings. Tessera uses
combinations of shape and color so community identity does not depend on
color alone.

The Statistics tab asks whether what the Research tab describes is more
than the size and density of the network would produce on their own,
the conditional uniform graph test. Clustering, degree centralization,
path concentration, group separation, mean distance, degree
assortativity, how much of the network hangs together, and, for directed
networks, reciprocity and the triad classes, are each compared against
several hundred random networks under one of two null models. The E-I
index is tested by permuting the grouping rather than the ties.

No verdict rests on the proportion alone: each result is weighed by the
proportion itself, whether the network falls outside the range the
random networks produced, the sampling error on the proportion, and what
happens when the best-connected person is removed. A result that moves
back inside the range when one person leaves is reported as a fact about
that person. Every reading is written in counts rather than shares, and
any measure the run declined to make is listed with the reason. If a
local model is set up, results can be requested in plain words, as a
methods-and-results paragraph, or as a reviewer's cautions.

### People, positions, and departures

With a people file, the Research tab reports for each property the
Krackhardt and Stern E-I index, Newman's nominal assortativity, and
agreement between the property and the groups found in the ties
(adjusted Rand index and normalized mutual information). Ties to people
the file does not describe are left out of all of these and counted.
Brokerage roles follow Gould and Fernandez (1989): each two step path
whose ends are not tied to each other is counted for the person in the
middle as coordinator, consultant, representative, gatekeeper, or
liaison, depending on which of the three share a category. Without
direction, representative and gatekeeper cannot be told apart and are
counted together. The Statistics tab can run its E-I permutation test on
a property instead of on the detected groups.

Core and periphery follows Borgatti and Everett (1999): every cut point
along the degree order is scored by the correlation between the network
and an ideal core of mutual ties beside a periphery with none, and
single moves across the boundary are then tried until none improves the
fit. Positions follow structural equivalence: each person's row of ties
is correlated with everyone else's, people are clustered on those
correlations by average linkage, and the number of positions is the one
with the highest average silhouette.

The what if removes the chosen people and measures the rest:
fragmentation, the share of pairs who cannot reach each other at all,
after Borgatti (2006), the people who lose every route to the main
piece, and the mean distance among those still connected. The key
player ranking removes each person in turn, and the set of three is
chosen greedily, so it is a good set rather than one proven to be best.

### What Tessera leaves out

Some methods are deliberately not offered. Exponential random graph
models and latent space models need specification decisions that belong
to the analyst, and a tool that made them silently would hide the most
important choices in the analysis. QAP correlation compares two
networks, and Tessera holds one. The small world sigma needs an ensemble
of random graphs and is easy to over read, so the Statistics tab reports
the two Watts and Strogatz ratios instead and says which half holds.

## Help

A Help screen opens from the header. It is a list of questions with
every answer closed, grouped by the situation rather than by the part of
the app: getting started, reading the map, going further, keeping your
work, the optional model, and when something is wrong. It closes with
the version, the license, and a link to the newest release.

Answers about a part of the screen end with a Show me button. It closes
Help, switches to the right tab, and walks through each part in turn: a
blue ringed oval closes in on the part, a pointer glides to it, and a
card says what it does, with Back, Next, and Done. Escape ends the walk
at any step, and with reduced motion turned on in the system, the walk
appears in place without movement.

![Show me pointing at the Layout menu on the Explore tab: the window is
dimmed except for a clear oval around the menu, ringed in blue, with a
pointer on the menu and a card reading Step 1 of 2, Layout, explaining
that the recommended layout comes first.](docs/screenshot-show-me.png)

## For developers

### Dependencies

Tessera is written in [R](https://www.r-project.org) and
[Shiny](https://shiny.posit.co).

The graph analysis uses:

- [igraph](https://r.igraph.org)
- [tidygraph](https://tidygraph.data-imaginist.com)

Figures use:

- [ggraph](https://ggraph.data-imaginist.com)
- [ggplot2](https://ggplot2.tidyverse.org)

The interface uses:

- [bslib](https://rstudio.github.io/bslib)

The interactive map is hand-written SVG rather than a charting library,
allowing direct control over keyboard navigation and accessibility
features.

### Tests and standards gates

Two checks need nothing installed and run in under a second each, so
they come first here and first in CI:

```bash
node tests/standards_test.mjs
node tests/palette_test.mjs
node tests/layout_test.mjs
```

The first is the house writing standard, run from `house-standards/`,
the copy every app in the portfolio carries. It rejects em and en
dashes, contractions, blocked words in comments, strings, or
documentation, and British spelling, and it holds every source file to a
comment floor of fifteen percent. The second is the color audit described under Accessibility. The
third checks the force layout behind the live map and then measures what
a frame costs on the machine it is run on, which is the number that
decides the size at which live layout is offered.

Run the R test suite:

```r
Rscript tests/run_tests.R
```

Run the browser checks:

```bash
npm install jsdom
node tests/dom_test.mjs
```

Two further suites drive the page the server actually sends rather than
markup written inside a test, so they need the app running. CI starts
it, saves the page, the client script, and the rendered control row,
then runs the appearance and full screen suites against those files.

The test suites cover:

- Network calculations against known answers
- Both dialects of the reproducible script
- Generated explanations
- Research statistics, including structural holes and group crossing
- File formats, including hostile GraphML
- People attributes and brokerage roles against hand counted cases
- Removal, fragmentation, core and periphery, and positions
- The runtime download checks: checksum, archive names, and links
- Every color token in all ten theme and palette states
- The house writing standard across every file
- Live server behavior
- Map rendering
- Keyboard interaction
- Full-screen behavior

## Contributing

See `CONTRIBUTING.md` for:

- Test requirements
- Writing conventions
- Adding graph measures or community algorithms
- Accessibility requirements

If you are citing this work, `CITATION.cff` provides the information
GitHub needs to generate a citation.

## Releases

Version history is available in `NEWS.md`.

Pushing a version tag creates a draft release, which is published by
hand after a look. Before drafting anything, the workflow runs the
writing, palette, and release note gates and checks that the tag
matches the version in `DESCRIPTION` and `R/info.R`. The release notes
combine the stable overview, installation instructions, highlights, and
license information with the matching version entry.

Example:

```bash
git tag -a v1.0.0 -m "Tessera 1.0.0"
git push --follow-tags
```

Every push and pull request runs the test suites through GitHub Actions.

## License

[PolyForm Noncommercial License 1.0.0](LICENSE.md). The full text is also at
<https://polyformproject.org/licenses/noncommercial/1.0.0>.

Personal use, personal study, hobby projects, teaching, academic research, and
use by charitable, educational, nonprofit, public research, public health, and
government organizations are permitted. Commercial use is not permitted without
a separate license.

Required notice: Copyright 2026 Abhik Roy.
