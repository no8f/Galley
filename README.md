# Galley

> [!WARNING]  
> This is a mainly AI Generated Project originaly intended to test Gemini's new models.
> It matured enough for me to actually use it, but expect issues

A native GNOME split-view **Typst** editor built in Vala with GTK 4 and Libadwaita, following the GNOME Human Interface Guidelines.

<img src="misc/screenshots/Screenshot From 2026-12-02 13-50-16.png" alt="RCraft Logo"/>

## Features

- **Resizable & Adaptive 3-Pane Split View:** Typst documentation on the left (`F1`), Typst source in the center, and live PDF preview on the right (`F9`).
- **External Resources & Citations (`Ctrl+Shift+R`):** Manage project images (`assets/`) and LaTeX BibTeX (`.bib`) / Hayagriva (`.yml`) bibliography sources from the header bar with thumbnail previews, one-click `#figure` / `#image` / `#bibliography` / `@citation` insertion, and live `@citation` auto-completion.
- **Syntax Highlighting & Prose Word Count:** Declarative GtkSourceView 5 language definition (`typst.lang`) covering markup, code expressions, math blocks, raw blocks, labels, references, and comments, paired with a status bar prose word counter that excludes Typst code, variables, function calls, math, and comments.
- **Auto-Completion:** combining interactive Typst snippets, context-aware `#` code / `$` math / `@` label & bibliography citation completion, and document word completion.
- **Multi-Language Spell Checking:** supporting simultaneous multi-language spell checking (e.g. English + German at once) with a quick language selector in the status bar.
- **Live PDF Preview:** Hardware-accelerated PDF rendering (`papers-view-4.0` / `Pps.View`) with asynchronous `typst compile` debouncing, scroll/page preservation, zoom modes (`Fit Width`, `Fit Page`, `Automatic`), inverted dark preview mode, inline compiler diagnostics (`GtkSource.AnnotationProvider` + `Adw.Banner`), and PDF export (`Ctrl+E`).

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
