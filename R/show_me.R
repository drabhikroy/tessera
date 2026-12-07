# show_me.R
# Show me: a short guided walk through the parts of the app that a Help
# question is about. Each step dims the window and closes a clear oval on
# one part, ringed in blue, while a pointer glides there and a card says
# what the part does, with Back, Next, and Done.
#
# Copyright Abhik Roy. Released under the PolyForm Noncommercial
# License 1.0.0. See LICENSE.md.
#
# The parts are named here once, with the tab each one lives on, how to
# find it on screen, and one sentence about it. Help points at a part by
# its key and the browser reads the same list, so a Help answer and the
# walk it offers can never describe the same control in two ways. The
# walk itself, the oval, the rings, and the pointer, lives in
# www/guide.js and the end of www/styles.css.

# Each part: the label on its card, the tab it lives on (or none for the
# links along the top), a CSS selector that finds it, the sentence the
# card shows, and whether it is something to press, in which case the
# pointer shows a press.
SHOW_ME_PARTS <- list(
  source = list(
    label = "Source", tab = "Explore", selector = "#dataset", press = TRUE,
    text = paste(
      "Source picks the network on the map: one of the samples or your",
      "own file. A sample is the quickest way to see what the app does.")),
  save = list(
    label = "Your work", tab = "Explore", selector = "#dl_session",
    press = TRUE,
    text = paste(
      "Save writes the whole view to one file on this computer. Resume",
      "beside it opens that file again, exactly as you left it.")),
  map = list(
    label = "The map", tab = "Explore", selector = "#map-host",
    text = paste(
      "Each dot is a person and each line a tie between two. Press a",
      "person to read about them, or drag one to move them.")),
  reading = list(
    label = "The reading panel", tab = "Explore",
    selector = ".reading-panel",
    text = paste(
      "The panel says in plain words what the map shows, and rewrites",
      "itself for whoever you press.")),
  color = list(
    label = "Color by", tab = "Explore", selector = "#color_by",
    press = TRUE,
    text = paste(
      "Color by chooses what the colors on the map stand for, such as the",
      "groups found in the ties or a column from your people file.")),
  size = list(
    label = "Size by", tab = "Explore", selector = "#size_by", press = TRUE,
    text = paste(
      "Size by picks the measure that makes a person larger. Each measure",
      "answers a different question about who matters.")),
  find = list(
    label = "Find a person", tab = "Explore", selector = "#person_pick",
    press = TRUE,
    text = paste(
      "Pick a name here to bring that person forward without hunting for",
      "them on the map.")),
  everyone = list(
    label = "Show everyone", tab = "Explore", selector = "#clear_pick",
    press = TRUE,
    text = "Show everyone steps back out to the whole network."),
  route = list(
    label = "Route finder", tab = "Explore", selector = "#route_ui",
    text = paste(
      "Choose two people and the shortest chain of ties between them",
      "lights up on the map.")),
  layout = list(
    label = "Layout", tab = "Explore", selector = "#layout_choice",
    press = TRUE,
    text = paste(
      "Layout arranges the map. The one recommended for this network",
      "comes first, and every other choice switches at once.")),
  next_layout = list(
    label = "Next layout", tab = "Explore", selector = ".map-next-layout",
    press = TRUE,
    text = paste(
      "This button on the map steps through the layouts one at a time,",
      "so the same people can be compared in each arrangement.")),
  springs = list(
    label = "Springs", tab = "Explore", selector = ".map-springs",
    press = TRUE,
    text = paste(
      "With springs on, dragging a person pulls their ties along, and",
      "everyone settles back to rest when you let go.")),
  fullscreen = list(
    label = "Full screen", tab = "Explore", selector = "#fs-toggle",
    press = TRUE,
    text = paste(
      "Full screen gives the map the whole window, which helps most",
      "with a large or crowded network.")),
  people = list(
    label = "People table", tab = "Explore", selector = "#people_section",
    text = paste(
      "Everyone in the network, one row each, with the measures that",
      "the map is sized by. Sort any column to rank people by it.")),
  research = list(
    label = "Research tab", tab = "Research", selector = "#research_body",
    text = paste(
      "The same network as statistics rather than sentences, with the",
      "community algorithms, the census, and a script that repeats it.")),
  compare = list(
    label = "Map layouts", tab = "Research", selector = "#layouts_body",
    text = paste(
      "This card scores every arrangement of the network on crossings,",
      "distance, group separation, and crowding, side by side, and says",
      "why the recommended one came first.")),
  stat_null = list(
    label = "Hold fixed", tab = "Statistics", selector = "#stat_null",
    press = TRUE,
    text = paste(
      "Hold fixed chooses what the random networks keep from yours,",
      "which decides the question each test answers.")),
  run_stats = list(
    label = "Run the tests", tab = "Statistics", selector = "#run_stats",
    press = TRUE,
    text = paste(
      "Nothing runs until this is pressed, because several hundred",
      "random networks take a few seconds to build.")),
  models = list(
    label = "Local models", tab = NA, selector = "#open_models",
    press = TRUE,
    text = paste(
      "Local models sets up an optional model on this computer that can",
      "put the reading into fuller sentences. Nothing leaves the machine.")),
  settings = list(
    label = "Settings", tab = NA, selector = "#open_settings", press = TRUE,
    text = paste(
      "Settings holds the light and dark modes and the color palettes,",
      "including palettes for color vision differences."))
)

# The list as the browser reads it, set on the window before any other
# script runs. toJSON escapes every string, so a sentence with a quote
# in it cannot end the script early.
show_me_script <- function(parts = SHOW_ME_PARTS) {
  wire <- lapply(parts, function(part) {
    list(label = part$label,
         tab = if (is.na(part$tab)) NULL else part$tab,
         selector = part$selector,
         text = part$text,
         press = isTRUE(part$press))
  })
  json <- jsonlite::toJSON(wire, auto_unbox = TRUE, null = "null")
  # A closing script tag inside the JSON would end the element, so the
  # slash is escaped the way JSON allows.
  json <- gsub("</", "<\\/", json, fixed = TRUE)
  tags$script(HTML(paste0("window.TESSERA_SHOW_ME = ", json, ";")))
}

# One button that walks through the parts a Help answer is about, with
# what it covers written beside it, so a reader knows what the press
# will do before pressing. An unknown key stops the app at start rather
# than producing a button that does nothing.
show_me_button <- function(keys) {
  missing <- setdiff(keys, names(SHOW_ME_PARTS))
  if (length(missing)) {
    stop("Show me has no part named ", paste(missing, collapse = ", "))
  }
  labels <- vapply(SHOW_ME_PARTS[keys], `[[`, "", "label")
  parts <- if (length(labels) > 1) {
    paste0(length(labels), " steps: ", paste(labels, collapse = ", "))
  } else {
    labels
  }
  div(class = "show-me",
    tags$button(type = "button", class = "show-me-link",
      `data-show-me` = paste(keys, collapse = " "),
      title = paste("Walks through", paste(labels, collapse = ", ")),
      tags$span(class = "show-me-dot", `aria-hidden` = "true"),
      "Show me"),
    tags$span(class = "show-me-parts", parts))
}
