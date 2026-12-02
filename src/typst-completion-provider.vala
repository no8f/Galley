namespace Galley {

    public class TypstCompletionProposal : Object, GtkSource.CompletionProposal {
        public string label { get; construct; }
        public string insert_text { get; construct; }
        public string detail { get; construct; }
        public string icon_name { get; construct; }
        public int cursor_back { get; construct; }
        public bool replace_at_prefix { get; construct; }

        public TypstCompletionProposal (
            string label,
            string insert_text,
            string detail,
            string icon_name = "lang-function-symbolic",
            int cursor_back = 0,
            bool replace_at_prefix = false
        ) {
            Object (
                label: label,
                insert_text: insert_text,
                detail: detail,
                icon_name: icon_name,
                cursor_back: cursor_back,
                replace_at_prefix: replace_at_prefix
            );
        }

        public string? get_typed_text () {
            return label;
        }
    }

    public class TypstCompletionProvider : Object, GtkSource.CompletionProvider {
        private struct Entry {
            public string label;
            public string insert_text;
            public string detail;
            public string icon;
            public int cursor_back;
        }

        private enum Mode {
            NONE,
            CODE,
            MATH,
            LABEL
        }

        private Mode current_mode = Mode.NONE;
        private Regex? label_regex = null;
        private unowned ResourceManager? resource_manager = null;

        private const Entry[] CODE_ENTRIES = {
            // Keywords
            { "let", "let ", "Define variable or function", "text-x-script-symbolic", 0 },
            { "set", "set ", "Set default styling rules", "preferences-system-symbolic", 0 },
            { "show", "show ", "Transform elements with a show rule", "preferences-system-symbolic", 0 },
            { "import", "import \"\"", "Import a module or package", "document-open-symbolic", 1 },
            { "include", "include \"\"", "Include another Typst file", "document-open-symbolic", 1 },
            { "context", "context ", "Access contextual state or counters", "text-x-script-symbolic", 0 },
            { "if", "if ", "Conditional expression", "text-x-script-symbolic", 0 },
            { "else", "else ", "Fallback branch", "text-x-script-symbolic", 0 },
            { "for", "for ", "Loop over collection", "text-x-script-symbolic", 0 },
            { "while", "while ", "Loop while condition holds", "text-x-script-symbolic", 0 },
            { "return", "return ", "Return value from function", "text-x-script-symbolic", 0 },
            { "none", "none", "Empty value", "text-x-script-symbolic", 0 },
            { "auto", "auto", "Automatic value", "text-x-script-symbolic", 0 },
            { "true", "true", "Boolean true", "text-x-script-symbolic", 0 },
            { "false", "false", "Boolean false", "text-x-script-symbolic", 0 },

            // Document & Page structure
            { "document", "document(title: \"\")", "Set PDF document metadata", "x-office-document-symbolic", 2 },
            { "page", "page(paper: \"a4\")", "Configure page layout and margins", "x-office-document-symbolic", 1 },
            { "pagebreak", "pagebreak()", "Insert a page break", "insert-text-symbolic", 0 },
            { "colbreak", "colbreak()", "Insert a column break", "insert-text-symbolic", 0 },
            { "heading", "heading(level: 1)[]", "Section heading", "format-text-bold-symbolic", 1 },
            { "outline", "outline(indent: auto)", "Table of contents", "view-list-symbolic", 0 },
            { "bibliography", "bibliography(\"\")", "Insert bibliography", "accessories-dictionary-symbolic", 2 },

            // Text & Typography
            { "text", "text()", "Style text font, size, and color", "format-text-rich-symbolic", 1 },
            { "par", "par(justify: true)", "Configure paragraph layout", "format-justify-fill-symbolic", 1 },
            { "strong", "strong[]", "Bold text", "format-text-bold-symbolic", 1 },
            { "emph", "emph[]", "Italicized text", "format-text-italic-symbolic", 1 },
            { "underline", "underline[]", "Underlined text", "format-text-underline-symbolic", 1 },
            { "overline", "overline[]", "Overlined text", "format-text-underline-symbolic", 1 },
            { "strike", "strike[]", "Strikethrough text", "format-text-strikethrough-symbolic", 1 },
            { "highlight", "highlight[]", "Highlight text background", "format-text-rich-symbolic", 1 },
            { "smallcaps", "smallcaps[]", "Small capitals text", "format-text-rich-symbolic", 1 },
            { "sub", "sub[]", "Subscript text", "format-text-rich-symbolic", 1 },
            { "super", "super[]", "Superscript text", "format-text-rich-symbolic", 1 },
            { "raw", "raw(\"\")", "Raw/verbatim code", "utilities-terminal-symbolic", 2 },
            { "lorem", "lorem(50)", "Generate placeholder Latin text", "insert-text-symbolic", 1 },
            { "linebreak", "linebreak()", "Force a line break", "insert-text-symbolic", 0 },
            { "quote", "quote(block: true)[]", "Quotation block", "insert-text-symbolic", 1 },
            { "footnote", "footnote[]", "Insert a footnote", "insert-text-symbolic", 1 },

            // Layout & Containers
            { "align", "align(center)[]", "Align content", "format-justify-center-symbolic", 1 },
            { "block", "block()", "Block-level container", "view-grid-symbolic", 1 },
            { "box", "box()", "Inline-level container", "view-grid-symbolic", 1 },
            { "columns", "columns(2)[]", "Multi-column layout", "view-dual-symbolic", 1 },
            { "grid", "grid(columns: (1fr, 1fr), )", "Grid layout container", "view-grid-symbolic", 1 },
            { "table", "table(columns: 2, )", "Structured data table", "view-grid-symbolic", 1 },
            { "table.header", "table.header()", "Repeating table header row", "view-grid-symbolic", 1 },
            { "table.cell", "table.cell()[]", "Custom table cell", "view-grid-symbolic", 1 },
            { "table.hline", "table.hline()", "Horizontal table rule", "view-grid-symbolic", 0 },
            { "table.vline", "table.vline()", "Vertical table rule", "view-grid-symbolic", 0 },
            { "stack", "stack(dir: ltr, )", "Stack elements along an axis", "view-grid-symbolic", 1 },
            { "pad", "pad(x: 1em)[]", "Add padding around content", "view-grid-symbolic", 1 },
            { "place", "place(top + right)[]", "Float content at a position", "view-grid-symbolic", 1 },
            { "h", "h(1em)", "Horizontal spacing", "view-grid-symbolic", 1 },
            { "v", "v(1em)", "Vertical spacing", "view-grid-symbolic", 1 },
            { "move", "move(dx: 0pt, dy: 0pt)[]", "Offset content", "view-grid-symbolic", 1 },
            { "rotate", "rotate(90deg)[]", "Rotate content", "object-rotate-right-symbolic", 1 },
            { "scale", "scale(100%)[]", "Scale content", "zoom-in-symbolic", 1 },
            { "hide", "hide[]", "Reserve space without rendering", "view-conceal-symbolic", 1 },
            { "repeat", "repeat[]", "Repeat content across available width", "view-refresh-symbolic", 1 },

            // Media, Links & References
            { "figure", "figure([], caption: [])", "Captioned figure", "image-x-generic-symbolic", 16 },
            { "image", "image(\"\")", "Embed an image (PNG, JPEG, SVG)", "image-x-generic-symbolic", 2 },
            { "link", "link(\"\")[]", "Create a hyperlink", "insert-link-symbolic", 4 },
            { "ref", "ref(<>)", "Reference a labeled element", "insert-link-symbolic", 2 },
            { "cite", "cite(<>)", "Cite a bibliography entry", "accessories-dictionary-symbolic", 2 },

            // Lists
            { "list", "list([], [])", "Bulleted list", "view-list-bullet-symbolic", 1 },
            { "enum", "enum([], [])", "Numbered list", "view-list-ordered-symbolic", 1 },
            { "terms", "terms()", "Term / definition list", "view-list-symbolic", 1 },

            // Shapes & Colors
            { "rect", "rect()", "Rectangle shape", "draw-rectangle-symbolic", 1 },
            { "square", "square()", "Square shape", "draw-rectangle-symbolic", 1 },
            { "circle", "circle()", "Circle shape", "draw-circle-symbolic", 1 },
            { "ellipse", "ellipse()", "Ellipse shape", "draw-circle-symbolic", 1 },
            { "line", "line(length: 100%)", "Straight line", "insert-object-symbolic", 1 },
            { "polygon", "polygon()", "Closed polygon shape", "insert-object-symbolic", 1 },
            { "rgb", "rgb(\"#\")", "RGB color", "color-select-symbolic", 2 },
            { "luma", "luma(240)", "Grayscale color", "color-select-symbolic", 1 },
            { "cmyk", "cmyk(0%, 0%, 0%, 0%)", "CMYK color", "color-select-symbolic", 1 },
            { "oklab", "oklab()", "Oklab perceptual color", "color-select-symbolic", 1 },
            { "oklch", "oklch()", "Oklch perceptual color", "color-select-symbolic", 1 },
            { "gradient.linear", "gradient.linear()", "Linear color gradient", "color-select-symbolic", 1 },
            { "stroke", "stroke(paint: black, thickness: 1pt)", "Line stroke style", "color-select-symbolic", 1 },

            // Introspection & Utilities
            { "numbering", "numbering(\"1.1\", )", "Format counters with a pattern", "accessories-calculator-symbolic", 1 },
            { "counter", "counter()", "Access or modify a counter", "accessories-calculator-symbolic", 1 },
            { "state", "state(\"\")", "Manage stateful document values", "accessories-calculator-symbolic", 2 },
            { "query", "query()", "Query elements in the document", "edit-find-symbolic", 1 },
            { "measure", "measure()", "Measure content dimensions", "accessories-calculator-symbolic", 1 },
            { "metadata", "metadata()", "Attach queryable metadata", "document-properties-symbolic", 1 },
            { "datetime.today", "datetime.today().display()", "Current date", "x-office-calendar-symbolic", 0 },
            { "calc.sqrt", "calc.sqrt()", "Square root", "accessories-calculator-symbolic", 1 },
            { "calc.pow", "calc.pow()", "Exponentiation", "accessories-calculator-symbolic", 1 },
            { "calc.round", "calc.round()", "Round a number", "accessories-calculator-symbolic", 1 },
            { "sym", "sym.", "Insert a Unicode symbol", "insert-text-symbolic", 0 }
        };

        private const Entry[] MATH_ENTRIES = {
            // Greek lowercase & uppercase
            { "alpha", "alpha", "α", "accessories-calculator-symbolic", 0 },
            { "beta", "beta", "β", "accessories-calculator-symbolic", 0 },
            { "gamma", "gamma", "γ", "accessories-calculator-symbolic", 0 },
            { "delta", "delta", "δ", "accessories-calculator-symbolic", 0 },
            { "epsilon", "epsilon", "ε", "accessories-calculator-symbolic", 0 },
            { "zeta", "zeta", "ζ", "accessories-calculator-symbolic", 0 },
            { "eta", "eta", "η", "accessories-calculator-symbolic", 0 },
            { "theta", "theta", "θ", "accessories-calculator-symbolic", 0 },
            { "lambda", "lambda", "λ", "accessories-calculator-symbolic", 0 },
            { "mu", "mu", "μ", "accessories-calculator-symbolic", 0 },
            { "nu", "nu", "ν", "accessories-calculator-symbolic", 0 },
            { "xi", "xi", "ξ", "accessories-calculator-symbolic", 0 },
            { "pi", "pi", "π", "accessories-calculator-symbolic", 0 },
            { "rho", "rho", "ρ", "accessories-calculator-symbolic", 0 },
            { "sigma", "sigma", "σ", "accessories-calculator-symbolic", 0 },
            { "tau", "tau", "τ", "accessories-calculator-symbolic", 0 },
            { "phi", "phi", "φ", "accessories-calculator-symbolic", 0 },
            { "chi", "chi", "χ", "accessories-calculator-symbolic", 0 },
            { "psi", "psi", "ψ", "accessories-calculator-symbolic", 0 },
            { "omega", "omega", "ω", "accessories-calculator-symbolic", 0 },
            { "Gamma", "Gamma", "Γ", "accessories-calculator-symbolic", 0 },
            { "Delta", "Delta", "Δ", "accessories-calculator-symbolic", 0 },
            { "Theta", "Theta", "Θ", "accessories-calculator-symbolic", 0 },
            { "Lambda", "Lambda", "Λ", "accessories-calculator-symbolic", 0 },
            { "Pi", "Pi", "Π", "accessories-calculator-symbolic", 0 },
            { "Sigma", "Sigma", "Σ", "accessories-calculator-symbolic", 0 },
            { "Phi", "Phi", "Φ", "accessories-calculator-symbolic", 0 },
            { "Psi", "Psi", "Ψ", "accessories-calculator-symbolic", 0 },
            { "Omega", "Omega", "Ω", "accessories-calculator-symbolic", 0 },

            // Operators & Symbols
            { "sum", "sum", "∑ Summation", "accessories-calculator-symbolic", 0 },
            { "product", "product", "∏ Product", "accessories-calculator-symbolic", 0 },
            { "integral", "integral", "∫ Integral", "accessories-calculator-symbolic", 0 },
            { "integral.cont", "integral.cont", "∮ Contour integral", "accessories-calculator-symbolic", 0 },
            { "partial", "partial", "∂ Partial derivative", "accessories-calculator-symbolic", 0 },
            { "nabla", "nabla", "∇ Nabla / Del", "accessories-calculator-symbolic", 0 },
            { "infinity", "infinity", "∞ Infinity", "accessories-calculator-symbolic", 0 },
            { "forall", "forall", "∀ For all", "accessories-calculator-symbolic", 0 },
            { "exists", "exists", "∃ Exists", "accessories-calculator-symbolic", 0 },
            { "in", "in", "∈ Element of", "accessories-calculator-symbolic", 0 },
            { "in.not", "in.not", "∉ Not element of", "accessories-calculator-symbolic", 0 },
            { "subset", "subset", "⊂ Subset", "accessories-calculator-symbolic", 0 },
            { "subset.eq", "subset.eq", "⊆ Subset or equal", "accessories-calculator-symbolic", 0 },
            { "union", "union", "∪ Union", "accessories-calculator-symbolic", 0 },
            { "sect", "sect", "∩ Intersection", "accessories-calculator-symbolic", 0 },
            { "approx", "approx", "≈ Approximately equal", "accessories-calculator-symbolic", 0 },
            { "equiv", "equiv", "≡ Equivalent", "accessories-calculator-symbolic", 0 },
            { "neq", "neq", "≠ Not equal", "accessories-calculator-symbolic", 0 },
            { "lt.eq", "lt.eq", "≤ Less than or equal", "accessories-calculator-symbolic", 0 },
            { "gt.eq", "gt.eq", "≥ Greater than or equal", "accessories-calculator-symbolic", 0 },
            { "plus.minus", "plus.minus", "± Plus-minus", "accessories-calculator-symbolic", 0 },
            { "times", "times", "× Multiplication", "accessories-calculator-symbolic", 0 },
            { "dot.op", "dot.op", "⋅ Dot product", "accessories-calculator-symbolic", 0 },
            { "arrow.r", "arrow.r", "→ Right arrow", "accessories-calculator-symbolic", 0 },
            { "arrow.l", "arrow.l", "← Left arrow", "accessories-calculator-symbolic", 0 },
            { "arrow.l.r", "arrow.l.r", "↔ Double-headed arrow", "accessories-calculator-symbolic", 0 },
            { "arrow.r.double", "arrow.r.double", "⇒ Implies", "accessories-calculator-symbolic", 0 },
            { "arrow.l.r.double", "arrow.l.r.double", "⇔ If and only if", "accessories-calculator-symbolic", 0 },
            { "arrow.r.bar", "arrow.r.bar", "↦ Maps to", "accessories-calculator-symbolic", 0 },
            { "dots.h", "dots.h", "⋯ Horizontal ellipsis", "accessories-calculator-symbolic", 0 },
            { "dots.v", "dots.v", "⋮ Vertical ellipsis", "accessories-calculator-symbolic", 0 },
            { "RR", "RR", "ℝ Real numbers", "accessories-calculator-symbolic", 0 },
            { "NN", "NN", "ℕ Natural numbers", "accessories-calculator-symbolic", 0 },
            { "ZZ", "ZZ", "ℤ Integers", "accessories-calculator-symbolic", 0 },
            { "QQ", "QQ", "ℚ Rational numbers", "accessories-calculator-symbolic", 0 },
            { "CC", "CC", "ℂ Complex numbers", "accessories-calculator-symbolic", 0 },

            // Math Functions
            { "frac", "frac(, )", "Fraction", "accessories-calculator-symbolic", 3 },
            { "sqrt", "sqrt()", "Square root", "accessories-calculator-symbolic", 1 },
            { "root", "root(, )", "Nth root", "accessories-calculator-symbolic", 3 },
            { "vec", "vec()", "Column vector", "accessories-calculator-symbolic", 1 },
            { "mat", "mat(, ; , )", "Matrix", "accessories-calculator-symbolic", 6 },
            { "cases", "cases()", "Piecewise cases", "accessories-calculator-symbolic", 1 },
            { "lim", "lim_", "Limit", "accessories-calculator-symbolic", 0 },
            { "hat", "hat()", "Hat accent", "accessories-calculator-symbolic", 1 },
            { "tilde", "tilde()", "Tilde accent", "accessories-calculator-symbolic", 1 },
            { "bar", "bar()", "Overbar accent", "accessories-calculator-symbolic", 1 },
            { "bold", "bold()", "Bold math symbol", "accessories-calculator-symbolic", 1 },
            { "upright", "upright()", "Upright math text", "accessories-calculator-symbolic", 1 },
            { "cal", "cal()", "Calligraphic letter", "accessories-calculator-symbolic", 1 },
            { "bb", "bb()", "Blackboard bold", "accessories-calculator-symbolic", 1 },
            { "dif", "dif", "Differential d", "accessories-calculator-symbolic", 0 },
            { "sin", "sin()", "Sine", "accessories-calculator-symbolic", 1 },
            { "cos", "cos()", "Cosine", "accessories-calculator-symbolic", 1 },
            { "tan", "tan()", "Tangent", "accessories-calculator-symbolic", 1 },
            { "log", "log()", "Logarithm", "accessories-calculator-symbolic", 1 },
            { "ln", "ln()", "Natural logarithm", "accessories-calculator-symbolic", 1 },
            { "exp", "exp()", "Exponential", "accessories-calculator-symbolic", 1 },
            { "det", "det()", "Determinant", "accessories-calculator-symbolic", 1 }
        };

        construct {
            try {
                label_regex = new Regex ("<([_\\p{L}][_\\-\\.:\\p{L}\\p{N}]*)>", RegexCompileFlags.OPTIMIZE);
            } catch (RegexError e) {
                warning ("Failed to compile label regex: %s", e.message);
            }
        }

        public void set_resource_manager (ResourceManager rm) {
            this.resource_manager = rm;
        }

        public string? get_title () {
            return "Typst";
        }

        public int get_priority (GtkSource.CompletionContext context) {
            return 200;
        }

        public bool is_trigger (Gtk.TextIter iter, unichar ch) {
            return ch == '#' || ch == '@' || ch == '.' || ch == ':';
        }

        private Mode detect_mode (GtkSource.CompletionContext context, out string query) {
            query = "";
            Gtk.TextIter begin, end;
            if (!context.get_bounds (out begin, out end)) {
                return Mode.NONE;
            }

            unowned GtkSource.Buffer? buffer = context.get_buffer ();
            if (buffer == null) {
                return Mode.NONE;
            }

            // First check if cursor is inside a `@label` / `@citation:key` reference
            Gtk.TextIter label_scan = end;
            while (!label_scan.starts_line ()) {
                Gtk.TextIter prev = label_scan;
                prev.backward_char ();
                unichar c = prev.get_char ();
                if (c.isalnum () || c == '_' || c == '-' || c == '.' || c == ':') {
                    label_scan = prev;
                } else {
                    break;
                }
            }
            if (!label_scan.starts_line ()) {
                Gtk.TextIter at_iter = label_scan;
                at_iter.backward_char ();
                if (at_iter.get_char () == '@') {
                    query = buffer.get_text (label_scan, end, false);
                    return Mode.LABEL;
                }
            }

            // Walk backward over Typst identifier characters (letters, digits, _, -, .)
            Gtk.TextIter scan = end;
            while (!scan.starts_line ()) {
                Gtk.TextIter prev = scan;
                prev.backward_char ();
                unichar c = prev.get_char ();
                if (c.isalnum () || c == '_' || c == '-' || c == '.') {
                    scan = prev;
                } else {
                    break;
                }
            }

            query = buffer.get_text (scan, end, false);

            // Check the character immediately preceding the identifier
            if (!scan.starts_line ()) {
                Gtk.TextIter prefix_iter = scan;
                prefix_iter.backward_char ();
                unichar prefix = prefix_iter.get_char ();

                if (prefix == '#') {
                    return Mode.CODE;
                }
            }

            // Check GtkSourceView syntax context class for math mode
            if (buffer.iter_has_context_class (scan, "math")) {
                if (query.length > 0 || context.get_activation () == GtkSource.CompletionActivation.USER_REQUESTED) {
                    return Mode.MATH;
                }
            }

            // On explicit Ctrl+Space in code or markup, offer Typst symbols if query is non-empty
            if (context.get_activation () == GtkSource.CompletionActivation.USER_REQUESTED) {
                if (buffer.iter_has_context_class (scan, "no-spell-check")) {
                    return Mode.CODE;
                }
            }

            return Mode.NONE;
        }

        public void populate_store_for_testing (GLib.ListStore store, GtkSource.Buffer buffer, string label_query) {
            populate_store (store, Mode.LABEL, buffer, label_query);
        }

        private void populate_store (GLib.ListStore store, Mode mode, GtkSource.Buffer? buffer, string query) {
            store.remove_all ();
            if (mode == Mode.NONE) {
                return;
            }

            string casefold_query = query.casefold ();

            if (mode == Mode.LABEL) {
                var seen = new GenericSet<string> (str_hash, str_equal);

                if (buffer != null && label_regex != null) {
                    Gtk.TextIter start, end;
                    buffer.get_bounds (out start, out end);
                    string text = buffer.get_text (start, end, false);

                    MatchInfo info;
                    if (label_regex.match (text, 0, out info)) {
                        try {
                            while (info.matches ()) {
                                string name = info.fetch (1);
                                if (!seen.contains (name)) {
                                    seen.add (name);
                                    uint priority = 0;
                                    if (casefold_query.length == 0 ||
                                        GtkSource.Completion.fuzzy_match (name, casefold_query, out priority)) {
                                        store.append (new TypstCompletionProposal (
                                            name,
                                            name,
                                            "Document label",
                                            "insert-link-symbolic",
                                            0
                                        ));
                                    }
                                }
                                info.next ();
                            }
                        } catch (RegexError e) {
                            // Ignore regex iteration errors
                        }
                    }
                }

                // Append parsed BibTeX / Hayagriva bibliography citations
                if (resource_manager != null) {
                    var citations = resource_manager.get_citations ();
                    for (int i = 0; i < citations.length; i++) {
                        var entry = citations[i];
                        if (seen.contains (entry.key)) {
                            continue;
                        }

                        uint priority = 0;
                        bool matched = (casefold_query.length == 0) ||
                            GtkSource.Completion.fuzzy_match (entry.key, casefold_query, out priority);

                        if (!matched && casefold_query.length >= 2) {
                            matched = entry.author.casefold ().contains (casefold_query) ||
                                      entry.title.casefold ().contains (casefold_query) ||
                                      entry.year.casefold ().contains (casefold_query);
                        }

                        if (matched) {
                            seen.add (entry.key);
                            bool bare = entry.is_bare_typst_key ();
                            store.append (new TypstCompletionProposal (
                                entry.key,
                                bare ? entry.key : entry.get_typst_citation_expr (),
                                entry.get_summary (),
                                "accessories-dictionary-symbolic",
                                0,
                                !bare
                            ));
                        }
                    }
                }
                return;
            }

            unowned Entry[] entries = (mode == Mode.MATH) ? MATH_ENTRIES : CODE_ENTRIES;
            foreach (unowned Entry entry in entries) {
                uint priority = 0;
                if (casefold_query.length == 0 ||
                    GtkSource.Completion.fuzzy_match (entry.label, casefold_query, out priority)) {
                    store.append (new TypstCompletionProposal (
                        entry.label,
                        entry.insert_text,
                        entry.detail,
                        entry.icon,
                        entry.cursor_back
                    ));
                }
            }
        }

        public async GLib.ListModel populate_async (
            GtkSource.CompletionContext context,
            GLib.Cancellable? cancellable
        ) throws GLib.Error {
            var store = new GLib.ListStore (typeof (TypstCompletionProposal));
            string query;
            current_mode = detect_mode (context, out query);

            if (current_mode != Mode.NONE) {
                populate_store (store, current_mode, context.get_buffer (), query);
            }

            return store;
        }

        public void refilter (GtkSource.CompletionContext context, GLib.ListModel model) {
            var store = model as GLib.ListStore;
            if (store == null) {
                return;
            }

            string query;
            current_mode = detect_mode (context, out query);
            populate_store (store, current_mode, context.get_buffer (), query);
        }

        public void display (
            GtkSource.CompletionContext context,
            GtkSource.CompletionProposal proposal,
            GtkSource.CompletionCell cell
        ) {
            var item = proposal as TypstCompletionProposal;
            if (item == null) {
                return;
            }

            switch (cell.get_column ()) {
                case GtkSource.CompletionColumn.ICON:
                    cell.set_icon_name (item.icon_name);
                    break;
                case GtkSource.CompletionColumn.TYPED_TEXT:
                    string query;
                    detect_mode (context, out query);
                    if (query.length > 0) {
                        var attrs = GtkSource.Completion.fuzzy_highlight (item.label, query.casefold ());
                        if (attrs != null) {
                            cell.set_text_with_attributes (item.label, attrs);
                            return;
                        }
                    }
                    cell.set_text (item.label);
                    break;
                case GtkSource.CompletionColumn.COMMENT:
                    cell.set_text (item.detail);
                    break;
                default:
                    cell.set_text (null);
                    break;
            }
        }

        public void activate (
            GtkSource.CompletionContext context,
            GtkSource.CompletionProposal proposal
        ) {
            var item = proposal as TypstCompletionProposal;
            unowned GtkSource.Buffer? buffer = context.get_buffer ();
            if (item == null || buffer == null) {
                return;
            }

            Gtk.TextIter begin, end;
            if (!context.get_bounds (out begin, out end)) {
                return;
            }

            string unused_query;
            Mode active_mode = detect_mode (context, out unused_query);

            // Extend begin backward over dotted/hyphenated/colon identifier characters
            Gtk.TextIter scan = end;
            while (!scan.starts_line ()) {
                Gtk.TextIter prev = scan;
                prev.backward_char ();
                unichar c = prev.get_char ();
                bool is_ident = c.isalnum () || c == '_' || c == '-' || c == '.' ||
                                (active_mode == Mode.LABEL && c == ':');
                if (is_ident) {
                    scan = prev;
                } else {
                    break;
                }
            }

            if (item.replace_at_prefix && !scan.starts_line ()) {
                Gtk.TextIter at_iter = scan;
                at_iter.backward_char ();
                if (at_iter.get_char () == '@') {
                    scan = at_iter;
                }
            }

            buffer.begin_user_action ();
            buffer.delete (ref scan, ref end);
            buffer.insert (ref scan, item.insert_text, -1);

            if (item.cursor_back > 0) {
                scan.backward_chars (item.cursor_back);
                buffer.place_cursor (scan);
            }
            buffer.end_user_action ();
        }
    }
}
