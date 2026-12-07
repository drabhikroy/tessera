/* theme.js
   Dark and light are handled entirely by bslib's native toggle, which
   sets data-bs-theme on the document and persists the choice. This file
   now owns only the colorblind palette overlay, applied as a class on
   the body so the map's group colors shift without touching anything
   bslib manages. */

(function () {
  "use strict";

  /* The five color settings. Standard needs no class, since the base
     stylesheet is the standard palette; the other four each add one.
     The list is written out rather than derived, so a setting cannot be
     added to the app without also being removed here on the way out,
     which is how two palettes end up applied at once. */
  var PALETTE_CLASSES = ["cb-deutan", "cb-protan", "cb-tritan", "cb-mono"];

  function applyPalette(name) {
    PALETTE_CLASSES.forEach(function (cls) {
      document.body.classList.remove(cls);
    });
    if (name && name !== "standard") {
      document.body.classList.add("cb-" + name);
    }
  }

  /* Reports whether the stylesheet in this browser understands both
     modes. A stale cached stylesheet is the usual reason it does not. */
  function themeStylesheetLive() {
    var probe = document.createElement("div");
    probe.style.display = "none";
    probe.style.color = "var(--bg)";
    document.body.appendChild(probe);
    var root = document.documentElement;
    var was = root.getAttribute("data-bs-theme");
    root.setAttribute("data-bs-theme", "dark");
    var dark = window.getComputedStyle(probe).color;
    root.setAttribute("data-bs-theme", "light");
    var light = window.getComputedStyle(probe).color;
    root.setAttribute("data-bs-theme", was || "dark");
    probe.remove();
    return dark !== light;
  }

  function warnStale() {
    if (document.getElementById("stale-css-warning")) return;
    var bar = document.createElement("div");
    bar.id = "stale-css-warning";
    bar.setAttribute("role", "alert");
    bar.textContent = "This browser is using an older copy of the style " +
      "sheet, so the appearance toggle cannot take effect. Reload the " +
      "page holding Shift to fetch the current one.";
    document.body.appendChild(bar);
  }

  var TOUR_KEY = "tessera-tour-seen";

  function tourSeen() {
    try {
      return window.localStorage.getItem(TOUR_KEY) === "yes";
    } catch (e) {
      return false;
    }
  }

  if (window.Shiny) {
    /* Scrolls one element into view inside whatever is scrolling around
     it. Used after a model answers.

     The first version looked once on the next animation frame and gave
     up. That was too early: the message and the rendered answer arrive
     in the same flush, and the browser has not necessarily put the new
     markup in the document by the time the handler runs, so it found
     nothing and did nothing. This one looks for up to two seconds.

     It also scrolls the ancestor itself rather than relying on
     scrollIntoView, which walks up to the window and can move the page
     behind the panel instead of the panel. */
  function scrollWithin(target) {
    var parent = target.parentElement;
    while (parent && parent !== document.body) {
      var style = window.getComputedStyle(parent);
      var scrolls = /(auto|scroll)/.test(style.overflowY);
      if (scrolls && parent.scrollHeight > parent.clientHeight + 4) {
        var offset = target.offsetTop - parent.offsetTop;
        var still = window.matchMedia &&
          window.matchMedia("(prefers-reduced-motion: reduce)").matches;
        var top = Math.max(0, offset - 12);
        if (still || !parent.scrollTo) {
          parent.scrollTop = top;
        } else {
          parent.scrollTo({ top: top, behavior: "smooth" });
        }
        return true;
      }
      parent = parent.parentElement;
    }
    return false;
  }

  Shiny.addCustomMessageHandler("scroll-to", function (id) {
    var tries = 0;
    function look() {
      tries += 1;
      var target = document.getElementById(id);
      if (target) {
        if (!scrollWithin(target)) {
          var still = window.matchMedia &&
            window.matchMedia("(prefers-reduced-motion: reduce)").matches;
          target.scrollIntoView({
            behavior: still ? "auto" : "smooth",
            block: "nearest"
          });
        }
        return;
      }
      if (tries < 40) window.setTimeout(look, 50);
    }
    look();
  });

  Shiny.addCustomMessageHandler("set-palette", applyPalette);
    Shiny.addCustomMessageHandler("tour-seen", function (unused) {
      markTourSeen();
    });
    /* Told once per session, after the connection opens, so the server
       knows whether this is a first visit. */
    $(document).on("shiny:connected", function () {
      Shiny.setInputValue("tour_seen", tourSeen());
    });
  }

  /* The walkthrough steps between slides here, inside one open dialog,
     so moving on never closes and reopens it. The slide that leaves and
     the slide that arrives cross fade, which reduced motion turns off.
     Each slide's picture is an animated drawing with a clock of its own,
     which ran down while the slide was hidden, so the clock is set back
     to zero as the slide appears and the drawing plays from the start.
     The left and right arrow keys step too, and the new slide's title is
     read out for anyone using a screen reader. */
  function tourGo(modal, step) {
    var stage = modal.querySelector(".tour-stage");
    if (!stage) return;
    var count = Number(stage.getAttribute("data-count"));
    step = Math.max(1, Math.min(count, step));
    stage.setAttribute("data-step", String(step));
    var slides = stage.querySelectorAll(".tour-slide");
    Array.prototype.forEach.call(slides, function (slide, i) {
      var on = i + 1 === step;
      slide.classList.toggle("on", on);
      if (on) {
        slide.removeAttribute("aria-hidden");
        var art = slide.querySelector("svg");
        if (art && art.setCurrentTime) {
          try {
            art.setCurrentTime(0);
            if (art.unpauseAnimations) art.unpauseAnimations();
          } catch (e) {}
        }
      } else {
        slide.setAttribute("aria-hidden", "true");
      }
    });
    Array.prototype.forEach.call(modal.querySelectorAll(".tour-dot"),
      function (dot, i) { dot.classList.toggle("on", i + 1 === step); });
    var back = modal.querySelector(".tour-back");
    var next = modal.querySelector(".tour-next");
    var start = modal.querySelector(".tour-start");
    if (back) back.hidden = step === 1;
    if (next) next.hidden = step === count;
    if (start) start.hidden = step !== count;
    /* Focus stays on the control the reader is using. When the one they
       pressed disappears, at either end, it moves to the one that took
       its place, so the keyboard is never left on nothing. */
    var active = document.activeElement;
    if (active && active.hidden) {
      var landing = step === count ? start : next;
      if (landing && !landing.hidden) landing.focus();
    }
    var live = modal.querySelector(".tour-live");
    var title = slides[step - 1] && slides[step - 1].querySelector(".tour-title");
    if (live && title) {
      live.textContent = "Slide " + step + " of " + count + ": " + title.textContent;
    }
  }

  function tourStep(modal) {
    var stage = modal && modal.querySelector(".tour-stage");
    return stage ? Number(stage.getAttribute("data-step")) : 1;
  }

  function markTourSeen() {
    try { window.localStorage.setItem(TOUR_KEY, "yes"); } catch (e) {}
  }

  /* The dialog holding the walkthrough. Shiny puts the class given to
     modalDialog() on the dialog's body rather than on the dialog, and
     the buttons sit in the footer outside that body, so the walkthrough
     is found by its slides instead. */
  function tourDialogOf(el) {
    var modal = el && el.closest ? el.closest(".modal") : null;
    return modal && modal.querySelector(".tour-stage") ? modal : null;
  }

  document.addEventListener("click", function (ev) {
    var target = ev.target;
    if (!target || !target.closest) return;
    var modal = tourDialogOf(target);
    if (!modal) return;
    if (target.closest(".tour-next")) {
      tourGo(modal, tourStep(modal) + 1);
    } else if (target.closest(".tour-back")) {
      tourGo(modal, tourStep(modal) - 1);
    } else if (target.closest("[data-dismiss='modal'], [data-bs-dismiss='modal']")) {
      /* Skipping counts as having seen it. Without this a reader who
         skipped met the walkthrough again on every visit. */
      markTourSeen();
    }
  });

  document.addEventListener("keydown", function (ev) {
    var stage = document.querySelector(".modal.show .tour-stage");
    var modal = tourDialogOf(stage);
    if (!modal) return;
    if (ev.key === "ArrowRight") {
      tourGo(modal, tourStep(modal) + 1);
      ev.preventDefault();
    } else if (ev.key === "ArrowLeft") {
      tourGo(modal, tourStep(modal) - 1);
      ev.preventDefault();
    }
  });

  /* Restore the mode chosen on a previous visit, then make sure the
     toggle label matches whatever is actually on screen. */
  function restoreTheme() {
    var saved = null;
    try { saved = window.localStorage.getItem("tessera-theme"); } catch (e) {}
    var mode = saved === "light" || saved === "dark" ? saved : "dark";
    document.documentElement.setAttribute("data-bs-theme", mode);
    syncToggleLabel();
  }

  /* The toggle lives in the Settings dialog, which the server builds
     fresh each time it opens, with the light mode label baked in. In
     light mode that label named the mode already on screen. The label
     is set from the page itself instead, each time a dialog opens, so it
     always names the mode one press will switch to. */
  function syncToggleLabel() {
    var mode = document.documentElement.getAttribute("data-bs-theme");
    var dark = mode !== "light";
    document.querySelectorAll(".theme-toggle").forEach(function (btn) {
      btn.textContent = dark ? "Light mode" : "Dark mode";
      btn.setAttribute("aria-label", dark ?
        "Switch to light mode" : "Switch to dark mode");
    });
  }
  /* Bootstrap fires show before the dialog is visible, so the label is
     right on the first frame rather than corrected after it. */
  document.addEventListener("show.bs.modal", syncToggleLabel);
  document.addEventListener("shown.bs.modal", syncToggleLabel);
  window.TesseraTheme = { syncToggleLabel: syncToggleLabel };

  function ready() {
    restoreTheme();
    applyPalette("standard");
    if (!themeStylesheetLive()) warnStale();
  }
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", ready);
  } else {
    ready();
  }
})();
