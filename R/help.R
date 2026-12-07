# help.R
# The Help screen: everything a reader might need to look up, in short
# sections they can open one at a time.
#
# Copyright Abhik Roy. Released under the PolyForm Noncommercial
# License 1.0.0. See LICENSE.md.
#
# The shape is deliberate. Help that arrives as one long page is help
# nobody reads, because finding the paragraph that matters costs more
# than guessing. Each section here is a disclosure that starts closed,
# so the whole of it fits on one screen as a list of questions, and only
# the answer a reader asked for opens.
#
# The order follows the order a person meets the app rather than the
# order the code is arranged in: getting something on screen, reading
# it, going deeper, keeping the work, the optional model, then the two
# things people come to help for after something has gone wrong.
#
# Nothing here explains an idea that the reading panel already explains
# in place. Help that repeats the interface goes stale the moment the
# interface changes, and a reader who finds two different answers
# believes neither.

# One section. The heading is a question a person would actually ask,
# not the name of a feature, because a reader scanning this list is
# looking for their problem rather than for our vocabulary. Where the
# answer is about parts of the screen, `show` names them, and a Show me
# button at the foot of the answer walks the reader through each one in
# place (see R/show_me.R).
help_section <- function(question, ..., open = FALSE, show = NULL) {
  tags$details(class = "help-section", open = if (open) NA else NULL,
    tags$summary(question),
    div(class = "help-body", ...,
      if (length(show)) show_me_button(show)))
}

# A short labeled definition, used where a term in the app needs one
# sentence rather than a paragraph.
help_term <- function(term, meaning) {
  div(class = "help-term",
    tags$span(class = "term-name", term),
    tags$span(class = "term-meaning", meaning))
}

# The groups become tabs down the left rather than headings stacked in
# one column. Six groups of questions in a single scroll means a reader
# looking for the last one passes every answer in the first five. With
# the groups as a list, the screen only ever holds the questions from
# one of them, and the list itself says what else is here.
help_group <- function(title, ...) {
  bslib::nav_panel(title, div(class = "help-panel", ...))
}

help_body <- function() {
  tagList(
    div(class = "help-top",
      tags$p(class = "help-lede", paste(
        "Pick a group on the left, then the question that matches what",
        "you are trying to do. Nothing here is needed to use the app; the",
        "reading panel explains the map as you go.")),
      actionButton("help_tour", "Take the walkthrough instead",
                   class = "btn")),

    # The four groups below are the four situations a reader is in when
    # they open help: before they have loaded anything, while looking at
    # a map, while digging into the statistics, and after something has
    # gone wrong. Anything that does not belong to one of those is
    # probably not help.
    bslib::navset_pill_list(
      widths = c(3, 9),
      well = FALSE,
      help_group("Getting started",
    help_section("What do I need before I can use this", open = TRUE,
      tags$p(paste(
        "A list of connections, one per row. Two columns is enough: who",
        "the connection is from and who it is to. A third column can",
        "give each connection a strength, and without it every",
        "connection counts the same.")),
      tags$p(paste(
        "Save it as a CSV, or as a tab or semicolon separated file.",
        "Nothing else needs preparing: no identifier scheme, no dates,",
        "no ordering. The names can be people, teams, organizations, or",
        "anything else that connects to something.")),
      tags$p(class = "help-aside", paste(
        "If you would rather see what the app does before preparing",
        "anything, four sample networks are in the Source menu."))),

    # Formats come right after the first question because the next
    # thing a reader with data asks is whether theirs will do. Matrices
    # and network files are how most people hold a network they did not
    # collect themselves, and the limits are stated so a refusal later
    # is not a surprise.
    help_section("Which other files can I bring",
      tags$p(paste(
        "A who by whom matrix, the shape UCINET, Excel, and most survey",
        "tools export: names down the first column, the same names",
        "across the top, and a number in each cell. Zero means no tie.",
        "A matrix that mirrors itself is read without direction, and",
        "any other matrix is read from row to column.")),
      tags$p(paste(
        "A network file from another program: GraphML, GML, or Pajek",
        "(.net). Whatever such a file records about each person, such",
        "as a department or a role, comes along as a people file would.",
        "Files up to 20 MB are read, and a GraphML file that declares",
        "its own entities is refused, since a network never needs them."))),

    # The people file is optional and says so first. A reader who meets
    # a second file input with no explanation assumes it is required.
    help_section("What is a people file, and do I need one",
      tags$p(paste(
        "It is optional. A people file is a second table with one row",
        "per person: their name, exactly as the tie list writes it, in",
        "the first column, and anything you know about them in the rest,",
        "such as team, site, or role. Choose it under People beside the",
        "tie list.")),
      tags$p(paste(
        "With one, the map can be colored by any of those columns, the",
        "Research tab shows how much each team keeps to itself and who",
        "brokers between teams, and the Statistics tab can test whether",
        "the teams are more closed than chance. A column with a",
        "different value for nearly everyone, such as an email address,",
        "cannot group anyone and is set aside.")),
      tags$p(class = "help-aside", paste(
        "The product studio sample comes with team and site, and the",
        "two directed samples with seniority, so you can try this",
        "before preparing anything."))),

    help_section("Where does my data go",
      tags$p(paste(
        "Nowhere. The file is read into memory by the copy of R running",
        "on this machine and is never uploaded. There is no account, no",
        "server, and nothing that reports back.")),
      tags$p(paste(
        "The one exception is a setting you would have to change",
        "yourself. If you point the local model address at a machine",
        "other than this one, the computed sentences from the reading",
        "panel are sent there when you press Restate. The network data",
        "itself is never sent, even then."))),

    help_section("What is the fastest way to see whether this is useful", show = c("source", "map", "reading"),
      tags$p(paste(
        "Open a sample network, read the four cards beside the map, and",
        "click one person. That is the whole app in about a minute. The",
        "Overview tab has a worked example if you would rather read",
        "first.")))
      ),
      help_group("Reading the map",
    # This section and the next two are the questions the reading panel
    # answers in passing but that a reader often wants stated plainly
    # somewhere they can go back to.
    help_section("What do the shapes and colors mean", show = c("map", "color"),
      tags$p(paste(
        "Both mark the group a person belongs to. The shape comes first",
        "and the color supports it, which is why the map still works in",
        "the monochrome setting and for every kind of color vision.")),
      tags$p(paste(
        "Groups are found from the connection pattern alone: people who",
        "connect to each other more than they connect to everyone else.",
        "The app does not know what a group means. A group is often a",
        "team, a location, or a shared piece of work, and the data",
        "cannot say which. A people file lets you check, by coloring",
        "the map by team or site instead."))),

    help_section("Why is one person bigger than another", show = "size",
      tags$p(paste(
        "Size follows whichever measure is chosen under Size by. It is",
        "the same number the people table reports in that column, so the",
        "map and the table always agree.")),
      tags$p(paste(
        "Size is a position in this snapshot of connections. It is not",
        "importance, effort, or worth, and a person can be central in a",
        "network for reasons that have nothing to do with how well they",
        "do their job."))),

    # The five definitions use the words the interface uses rather than
    # the words the literature uses. Betweenness centrality is the
    # correct term and is no help at all to someone who has just seen a
    # column headed Between groups.
    help_section("What does each measure actually mean",
      help_term("Direct ties", paste(
        "How many people this person is connected to. The plainest",
        "measure and usually the first one worth looking at.")),
      help_term("Between groups", paste(
        "How often this person sits on the shortest path between two",
        "other people. A high score suggests traffic passes through",
        "them, which is a different thing from being well connected.")),
      help_term("Quick reach", paste(
        "How short this person's paths are to everyone else. Someone can",
        "have few connections and still reach the whole network fast.")),
      help_term("Well connected circle", paste(
        "Whether this person's connections are themselves well",
        "connected. It rewards being close to the center rather than",
        "being busy.")),
      help_term("Single point of failure", paste(
        "Removing this person would split the network into pieces. It is",
        "worth knowing about whatever their other scores say."))),

    # Worth its own section because it is the question that separates
    # reading a network from reporting one, and because a reader who
    # does not ask it tends to pick whichever measure agrees with what
    # they already believed.
    help_section("Why do the measures disagree about who matters",
      tags$p(paste(
        "Because they measure different things, and that disagreement is",
        "usually the interesting part. Someone with many connections and",
        "a low between groups score is busy inside their own group.",
        "Someone with few connections and a high between groups score is",
        "the only route between two parts of the network.")),
      tags$p(paste(
        "If one person leads on every measure, that is worth noticing",
        "too. It usually means the network is small or has one obvious",
        "center."))),

    # Two capabilities that a reader will not find by poking at the map,
    # because neither is a property of a person and neither has a
    # control that looks like what it does.
    help_section("How do I find the route between two people", show = "route",
      tags$p(paste(
        "Under the reading panel, choose two names and press Show the",
        "route. The shortest chain of connections between them lights up",
        "on the map and the names along it are listed in order.")),
      tags$p(paste(
        "There is often more than one shortest route and the app shows",
        "one of them. A route says these two people are this far apart",
        "in the ties you recorded. It does not say anything travels that",
        "way.")),
      tags$p(class = "help-aside", paste(
        "If the two are in separate pieces of the network, the app says",
        "so rather than showing nothing."))),

    help_section("Which ties matter most",
      tags$p(paste(
        "Mark ties, above the map, has two settings besides off.")),
      help_term("Only routes", paste(
        "Marks the ties whose removal would break the network into more",
        "pieces than before. Each one is the sole route between what",
        "sits on either side of it, so these are the ties a network",
        "misses first when someone leaves.")),
      help_term("Ties between groups", paste(
        "Marks every tie that joins two different groups. These are the",
        "connections that carry anything new into a cluster; the rest",
        "circulate what the cluster already has.")),
      tags$p(class = "help-aside", paste(
        "Both are marked with a dashed heavier line as well as a color,",
        "so they survive the monochrome setting."))),

    help_section("What can the map be colored by", show = "color",
      tags$p(paste(
        "Color by, in the row above the map, switches what the shapes",
        "and colors mean. Groups in the ties is the default. Core and",
        "periphery splits people into the densely tied center and the",
        "loosely tied edge. Positions groups people who are tied to the",
        "same others. Any column of a people file appears here too.")),
      tags$p(paste(
        "The people stay where they are when the coloring changes, so",
        "you can switch back and forth and watch which boundaries move.",
        "The key, the ties marked as crossing between groups, and the",
        "downloaded figure all follow the coloring."))),

    # The two ways to move people, side by side, because they answer
    # different questions and a reader reaching for one may want the
    # other.
    help_section("Moving people on the map", show = c("map", "springs"),
      tags$p(paste(
        "Drag anyone to move them. With springs on, the people tied to",
        "them follow, the pull growing weaker a few ties out, and when",
        "you let go they stay where you put them while everyone else",
        "springs back into place. It is the quickest way to see what a",
        "person is attached to and how firmly. The springs button on the",
        "map turns this off, so a drag moves only that one person.")),
      tags$p(paste(
        "Live layout is the other way: it rearranges the whole map with",
        "forces, from scratch, and stops once it settles. Double press a",
        "person, or press P with them focused, to pin them in place for",
        "either. Drag empty space to move the whole map; flick it and it",
        "glides to a stop."))),

    # Written for a reader deciding between layouts, so it opens with
    # where the choice lives and closes with the reassurance that the
    # choice cannot change any result.
    help_section("Which layout should I use", show = c("layout", "next_layout", "compare"),
      tags$p(paste(
        "Layout, in the row above the map, lists every arrangement that",
        "suits this network, and the button with an arrow on the map",
        "steps through them one at a time. The change is immediate:",
        "every layout is worked out ahead of time and kept in the",
        "browser, so switching never waits for anything. People glide",
        "to their new places, so you can follow someone across the",
        "change, and the selection, the zoom, and the coloring stay as",
        "they were.")),
      tags$p(paste(
        "The first entry is the recommendation. A network with no",
        "loops is drawn as a tree, and ties that all run one way with",
        "no cycles are drawn in layers. Otherwise every layout is drawn",
        "and measured on how many ties cross, how closely distances on",
        "the map follow the steps between people, how cleanly the",
        "groups separate, and how many people sit on top of someone",
        "else, and the best balance wins, with crossings counting",
        "most. The Research tab shows the comparison and says why the",
        "recommendation won. Networks of more than",
        LAYOUT_COMPARE_LIMIT, "people open in the force layout",
        "without waiting for the comparison, which the Research tab",
        "can run on request.")),
      tags$p(paste(
        "No layout changes a single number. The measures, the groups,",
        "and the reading come from the ties, never from where people",
        "sit, so choose the one that makes the picture easiest to read.",
        "The figure you download and the R script both use the layout",
        "on screen."))),

    # Written as the steps a reader takes, since the control lives on
    # the person card and is easy to miss until someone is chosen.
    help_section("What happens if someone leaves",
      tags$p(paste(
        "Choose a person and press What if they left. They fade on the",
        "map, their ties drop out, and anyone who would lose every route",
        "to the rest of the network is ringed and named. The panel says",
        "how many pairs of people could still reach each other and how",
        "much longer the routes would become.")),
      tags$p(paste(
        "Add more people to try a group leaving together, and bring",
        "anyone back from the buttons under the card. The Research tab",
        "ranks everyone by how much their departure alone would cost,",
        "and offers the three departures that would cost the most",
        "together."))),

    help_section("How do I look at one person on their own", show = c("find", "everyone"),
      tags$p(paste(
        "Click them on the map, or press Tab until they have focus and",
        "then Enter. Everything past their reach dims and the panel",
        "rewrites itself for them. Find a person above the map picks",
        "someone by name. To step out, click empty space, use Back to the",
        "whole network, or set Find a person back to Choose.")))
      ),
      help_group("Going further",
    help_section("What is in the Research tab", show = "research",
      tags$p(paste(
        "The same network, with the statistics rather than the",
        "sentences: extended centralities, a choice of community",
        "detection algorithms, global diagnostics, the dyad and triad",
        "census, core and periphery, structural equivalence positions,",
        "and a ranking of whose departure would cost the network most.",
        "With a people file it adds how each property's categories mix",
        "and the brokerage roles between them.")),
      tags$p(paste(
        "It also writes a runnable script that reproduces the analysis",
        "outside the app, in either igraph or tidygraph and ggraph. Both",
        "draw every view of the map: the groups found in the ties, core",
        "and periphery, positions, a property from your people file, and",
        "who is cut off when people leave. Take the first to drop into an",
        "existing analysis, the second to stay in the tidyverse and get",
        "maps you can restyle and save with ggsave()."))),

    help_section("Which community algorithm should I use",
      tags$p(paste(
        "Louvain is a reasonable default and is what the Explore tab",
        "uses. The others are offered because no algorithm is correct",
        "for every network, and running two is a cheap way to find out",
        "how stable the grouping is.")),
      tags$p(paste(
        "If two algorithms draw the same boundaries, the grouping is",
        "telling you something about the network. If they disagree",
        "sharply, the boundaries are weak and any story built on them",
        "should say so."))),

    # Each role gets one line, because the five names sound alike and
    # a reader needs to compare them side by side rather than read a
    # paragraph about each. The citation is given for anyone writing up
    # a result that uses them.
    help_section("What do the brokerage roles mean",
      tags$p(paste(
        "They come from Gould and Fernandez (1989) and need a people",
        "file. A broker is the middle person on a path of two ties whose",
        "ends are not tied to each other, and the role depends on which",
        "of the three share a category.")),
      help_term("Coordinator", "All three in the same category."),
      help_term("Consultant", paste(
        "The two ends share a category and the broker is from another.")),
      help_term("Representative", paste(
        "The broker shares a category with the sender and passes",
        "something out to another category.")),
      help_term("Gatekeeper", paste(
        "The broker shares a category with the receiver and lets",
        "something in from outside.")),
      help_term("Liaison", "All three in different categories."),
      tags$p(class = "help-aside", paste(
        "Representative and gatekeeper differ only by direction, so on a",
        "network without direction they are counted together."))),

    # The three ideas the Research tab adds beyond the classical
    # measures, each with its source, since a reader citing a number
    # needs the paper behind it.
    help_section("What are core and periphery, and positions",
      help_term("Core and periphery", paste(
        "Borgatti and Everett (1999). The best split of the network into",
        "a core whose members are tied to each other and a periphery",
        "whose members are not. The fit is the correlation between the",
        "network and that ideal: near one is a clear core, near zero",
        "means the network has none worth naming.")),
      help_term("Positions", paste(
        "Structural equivalence (Lorrain and White 1971). People are",
        "grouped by how alike their ties are, so two people who never",
        "speak share a position when they deal with the same others.",
        "The number of positions is the one that separates them most",
        "cleanly, by average silhouette (Rousseeuw 1987).")),
      help_term("Fragmentation", paste(
        "Borgatti (2006). The share of pairs of people who cannot reach",
        "each other at all, used to rank whose departure would cost the",
        "network the most."))),

    # The Research tab holds measures a reader will not have met in the
    # Explore tab, and a column headed constraint with no explanation
    # anywhere is worse than no column.
    help_section("What are the measures in the Research tab",
      help_term("Constraint", paste(
        "Burt's measure of how far a person's contacts are already",
        "connected to each other. A low score means their contacts are",
        "largely strangers, which is the brokerage position: they are",
        "the route between parts that would otherwise not meet.")),
      help_term("Effective size", paste(
        "The same idea from the other side. Contacts minus the",
        "redundancy among them, so ten contacts who all know each other",
        "count for far less than ten who do not.")),
      help_term("Coreness", paste(
        "The deepest nested core a person belongs to. It separates a",
        "dense center from a fringe in a way the count of ties cannot,",
        "since a person can have many ties and all of them to the",
        "edge.")),
      help_term("Degree centralization", paste(
        "How far the network is from one where a single person holds",
        "every tie. Two networks with the same density can be a hub and",
        "spoke or an even mesh, and this is what tells them apart.")),
      help_term("Degree assortativity", paste(
        "Whether well connected people connect to other well connected",
        "people. Positive is the usual pattern in social networks. A",
        "clearly negative value points to a hub and spoke arrangement",
        "and is worth stopping on.")),
      help_term("E-I index", paste(
        "Krackhardt and Stern's measure of group crossing, from minus",
        "one when every tie stays inside a group to plus one when every",
        "tie crosses between groups. It is the plainest answer to",
        "whether the groups are talking to each other.")),
      help_term("Dyad and triad census", paste(
        "Counts of how pairs and triples are arranged. It needs",
        "direction, so it works on the two directed samples and on any",
        "directed data you bring. Compare the advice sample against the",
        "messaging one: advice runs one way and comes back mostly",
        "asymmetric, messages are answered and come back mostly",
        "mutual."))),

    # The Statistics tab is the one place in the app that produces a
    # number a reader might put in a report, so the section explaining
    # it leads with what the number cannot support.
    help_section("What is the Statistics tab for", show = c("stat_null", "run_stats"),
      tags$p(paste(
        "Every number in the Research tab describes what is in front of",
        "you. A network of a given size and density already has a",
        "clustering, a centralization, and a group separation before",
        "anyone has done anything social, so a number on its own cannot",
        "say whether a pattern means anything.")),
      tags$p(paste(
        "The tests compare what was measured against several hundred",
        "random networks that hold one feature of yours fixed. This is",
        "the conditional uniform graph test, standard in network",
        "analysis since Anderson, Butts, and Carley showed in 1999 how",
        "strongly size and density alone drive these measures.")),
      help_term("Holding people and ties fixed", paste(
        "Asks whether the pattern exceeds what this much connection",
        "among this many people would give on its own.")),
      help_term("Holding each person's ties fixed", paste(
        "A harder question: whether the pattern exceeds what these",
        "particular people, with exactly the ties they each have, would",
        "give. A result that survives this is a claim about arrangement",
        "rather than about volume.")),
      help_term("The p value", paste(
        "The share of random networks that reached the observed value",
        "or beyond. Small means chance rarely produces what you have.",
        "It does not mean the pattern is large, useful, or caused by",
        "anything in particular.")),
      tags$p(class = "help-aside", paste(
        "One exception to read the other way round: in the connection",
        "count section, a small value means the fitted heavy tailed",
        "shape does not describe your data."))),

    help_section("What these tests cannot tell you",
      tags$p(paste(
        "They cannot say what caused a pattern. They cannot say a",
        "pattern matters, since that depends on what you are deciding",
        "and no test knows that.")),
      tags$p(paste(
        "They also cannot speak about change, because this is one",
        "snapshot of recorded ties. Comparing two networks, or the same",
        "network at two times, needs methods this app does not carry.",
        "The reproducible script in the Research tab is the exit into",
        "that work."))),

    help_section("What does modularity tell me",
      tags$p(paste(
        "How cleanly the network divides. Below about 0.3 the boundaries",
        "are weak enough that a different algorithm would likely draw",
        "them elsewhere, and the app says so rather than announcing",
        "groups. Above it, the division is doing real work.")))
      ),

    # Saving is where a reader turns after losing something, so this
    # group says plainly which things persist on their own and which do
    # not, rather than only how to press Save.
      help_group("Keeping your work",
    help_section("How do I save what I am looking at", show = "save",
      tags$p(paste(
        "Save, beside the network menu, writes a session file. It holds",
        "the connections themselves along with how you were looking at",
        "them: the sizing measure, the labels, the sort order, the",
        "strength filter, the color setting, what the map is colored",
        "by, anyone taken out in a what if, the people file if there is",
        "one, and any selected person.")),
      tags$p(paste(
        "Resume reads one back. Because the file carries its own copy of",
        "the connections, it works even if the original spreadsheet has",
        "moved or changed. It is plain JSON, so you can open it in any",
        "editor to see exactly what it holds."))),

    help_section("What is saved automatically and what is not",
      tags$p(paste(
        "Settings that belong to the machine rather than to the work are",
        "remembered on their own: the color setting, the model address,",
        "the model name, and the setup route. Those follow you into the",
        "next session without a file.")),
      tags$p(paste(
        "Nothing about the network is remembered automatically. If you",
        "want the work back, save it."))),

    help_section("How do I get a figure or a table out",
      tags$p(paste(
        "The downloads sit above the people table. People writes the",
        "full table as CSV, Summary writes the reading panel as text",
        "with its caveat attached, and Everything writes every table,",
        "both scripts, and the figure into one ZIP.")),
      tags$p(paste(
        "The map figure comes as PNG, SVG, or PDF, at the width of a",
        "single journal column, one and a half columns, two columns, or",
        "a slide. SVG and PDF keep their text as text, so it can be set",
        "in a journal's own type. The figure follows your color setting",
        "and whatever the map is colored by.")),
      tags$p(class = "help-aside", paste(
        "A cell in an exported table that begins with an equals sign,",
        "plus, minus, or at sign is written with a leading apostrophe,",
        "so a spreadsheet shows it as text rather than running it as a",
        "formula.")))
      ),
      help_group("The optional model",
    # The model sections lead with what it does not do. Readers arrive
    # at this feature either expecting an assistant or suspecting their
    # data is being sent somewhere, and both are answered before the
    # instructions start.
    help_section("What does the local model do, and do I need one", show = "models",
      tags$p(paste(
        "It rewords the reading panel in its own voice. That is all. It",
        "never produces a number, never sees the network, and its answer",
        "appears beneath the computed text rather than in place of it,",
        "so the two can always be compared.")),
      tags$p(paste(
        "You do not need one. Every measure and every sentence is",
        "computed by the app without any model involved."))),

    help_section("How do I set one up",
      tags$p(paste(
        "Local models in the header opens a screen with three steps.",
        "Step one is a choice between two routes.")),
      tags$p(paste(
        "Guided checks what is on the machine, says what is missing, and",
        "hands you the one command that installs it. The app runs",
        "nothing on your behalf in this route.")),
      tags$p(paste(
        "Managed downloads the runtime into a folder belonging to this",
        "app and runs it from there. Nothing is installed into the",
        "system, and deleting that folder undoes all of it, models",
        "included. The download is checked against the checksum the",
        "vendor publishes before it is opened, and a mismatch installs",
        "nothing. Windows is offered the guided route.")),
      tags$p(class = "help-aside", paste(
        "The first install is a download of about 200 MB on macOS and",
        "about 1.7 GB on Linux, and the first start can take up to half",
        "a minute. Both report progress, and pressing the control again",
        "while it works does nothing."))),

    help_section("Which model should I choose",
      tags$p(paste(
        "Any of the four in the list does this job. Bigger models write",
        "better summaries and ask for more memory and more patience.")),
      tags$p(paste(
        "Check this machine, in step three, reads your memory and core",
        "count and marks each model as comfortable, workable, or too",
        "large, then suggests one. It says what it reads before it reads",
        "it, and nothing leaves the machine.")))
      ),

    # The last group is written for someone who is already annoyed:
    # every section starts with the symptom in their words rather than
    # with the name of the part that failed.
      help_group("When something is wrong",
    help_section("My file will not load",
      tags$p(paste(
        "The app names what the file needs rather than what the parser",
        "objected to, so start with the message it gave you. The usual",
        "causes are a first row that is data rather than column names,",
        "only one column, or a network file whose ending does not match",
        "what is inside it.")),
      tags$p(paste(
        "A quick test: open a sample network. If that works, the app is",
        "fine and the file is the thing to look at."))),

    help_section("The panel says no local model answered",
      tags$p(paste(
        "Three different things produce that message, and the message",
        "says which. Either nothing is answering at the address, or",
        "something is answering but holds no model, or it holds a",
        "different model than the name in Settings.")),
      tags$p(paste(
        "The Set up a local model control beside the message opens the",
        "screen that fixes all three."))),

    # The three answers here are in order of how much they change: hide
    # connections, then narrow to one group, then give the map more
    # room. A reader who starts with full screen still has the tangle.
    help_section("The map looks tangled or too crowded", show = c("layout", "fullscreen"),
      tags$p(paste(
        "Try another layout first: Groups apart, Stress, or Backbone",
        "often opens a tangle that the force layout leaves knotted.",
        "Raise Least tie strength to hide the weakest connections, which",
        "usually reveals the structure underneath. Choosing a group in",
        "the key lights only that group. Names on the map can be set to",
        "key people only, or turned off.")),
      tags$p(paste(
        "Full screen gives the map the whole window, and the reading",
        "panel can be resized by its left edge or folded away."))),

    # This one names the audit on purpose. A reader who cannot separate
    # two groups should know the difference between a limit of the
    # design and a fault worth reporting.
    help_section("I cannot tell two groups apart", show = c("color", "settings"),
      tags$p(paste(
        "Settings holds five color settings: standard, three tuned for",
        "different kinds of color vision, and one that removes color",
        "altogether and lets shape carry the groups on its own.")),
      tags$p(paste(
        "Every color in every one of those settings is measured against",
        "the WCAG 2.2 AA thresholds by a test that fails the build, so",
        "if two groups are hard to tell apart in any of them, that is a",
        "fault worth reporting rather than something to work around."))),

    # Kept in this group rather than in its own, because a person
    # looking for it is usually looking for it after something did not
    # respond the way they expected.
    help_section("Keyboard and screen reader use",
      tags$p(paste(
        "Every person on the map takes focus with Tab and opens with",
        "Enter or Space. Every control clears the 44 pixel target size.",
        "The reading panel is text, so it reads in order.")),
      tags$p(paste(
        "The app respects a reduced motion preference: the walkthrough",
        "animations and the panel transitions stop.")))
      )
    ),

    tags$p(class = "help-foot",
      paste0(APP_NAME, " ", APP_VERSION, ". Copyright 2026 Abhik Roy, ",
             "released under the "),
      tags$a(href = "https://polyformproject.org/licenses/noncommercial/1.0.0",
             target = "_blank", rel = "noopener", .noWS = "outside",
             "PolyForm Noncommercial License 1.0.0"),
      ". The newest version is always on the ",
      tags$a(href = "https://github.com/drabhikroy/tessera/releases/latest",
             target = "_blank", rel = "noopener", .noWS = "outside",
             "releases page"),
      ", and the repository holds an issue tracker for anything that",
      " is wrong.")
  )
}
