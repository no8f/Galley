# Galley

A native GNOME split-view **Typst** editor built in Vala with GTK 4 and Libadwaita, following the GNOME Human Interface Guidelines. Named after the printer's *galley proof*, where live typeset copy is inspected side-by-side before print.

## Features

- **Resizable & Adaptive 3-Pane Split View:** Uses `Adw.MultiLayoutView` with user-resizable `Gtk.Paned` dividers on desktop and `Adw.OverlaySplitView` drawers on narrow windows — Typst documentation on the left (`F1`), Typst source in the center, and live PDF preview on the right (`F9`).
- **Typst Documentation Browser:** Built-in left pane powered by `WebKitGTK 6` (`WebKit.WebView`) browsing `https://typst.app/docs/` with back/forward history, section quick-jump menu, OSD loading indicator, offline retry view, and external link delegation.
- **External Resources & Citations (`Ctrl+Shift+R`):** Manage project images (`assets/`) and LaTeX BibTeX (`.bib`) / Hayagriva (`.yml`) bibliography sources from the header bar with thumbnail previews, one-click `#figure` / `#image` / `#bibliography` / `@citation` insertion, and live `@citation` auto-completion.
- **Syntax Highlighting & Prose Word Count:** Declarative GtkSourceView 5 language definition (`typst.lang`) covering markup, code expressions, math blocks, raw blocks, labels, references, and comments, paired with a status bar prose word counter that excludes Typst code, variables, function calls, math, and comments.
- **Auto-Completion:** Powered by `GtkSource.Completion` combining interactive Typst snippets, context-aware `#` code / `$` math / `@` label & bibliography citation completion, and document word completion.
- **Multi-Language Spell Checking:** Powered by `libspelling`, supporting simultaneous multi-language spell checking (e.g. English + German at once) with a quick language selector in the status bar.
- **Live PDF Preview:** Hardware-accelerated PDF rendering via GNOME Papers (`papers-view-4.0` / `Pps.View`) with asynchronous `typst compile` debouncing, scroll/page preservation, zoom modes (`Fit Width`, `Fit Page`, `Automatic`), inverted dark preview mode, inline compiler diagnostics (`GtkSource.AnnotationProvider` + `Adw.Banner`), and PDF export (`Ctrl+E`).

## Dependencies

- `valac`, `vapigen`, `meson`, `ninja`
- `gtk4 >= 4.14`
- `libadwaita-1 >= 1.8`
- `gtksourceview-5 >= 5.18`
- `libspelling-1 >= 0.4` (and Enchant/Hunspell dictionaries such as `hunspell-en_us`)
- `webkitgtk-6.0`
- `papers-document-4.0` & `papers-view-4.0` (with GIR files)
- `typst` CLI in `PATH`

## Building and Running

```bash
meson setup builddir
ninja -C builddir
meson test -C builddir
./builddir/src/galley
```

To install system-wide:

```bash
sudo ninja -C builddir install
```
