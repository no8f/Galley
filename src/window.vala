namespace Galley {

    [GtkTemplate (ui = "/io/github/galley/Galley/ui/window.ui")]
    public class Window : Adw.ApplicationWindow {
        [GtkChild] private unowned Adw.ToastOverlay toast_overlay;
        [GtkChild] private unowned Adw.MultiLayoutView multi_layout;
        [GtkChild] private unowned Gtk.Paned docs_paned;
        [GtkChild] private unowned Gtk.Paned paned;
        [GtkChild] private unowned Adw.OverlaySplitView narrow_docs_split_view;
        [GtkChild] private unowned Adw.OverlaySplitView narrow_split_view;
        [GtkChild] private unowned Adw.HeaderBar editor_header_bar;
        [GtkChild] private unowned Adw.WindowTitle window_title;
        [GtkChild] private unowned Gtk.ToggleButton docs_toggle_button;
        [GtkChild] private unowned Adw.SplitButton open_button;
        [GtkChild] private unowned Gtk.MenuButton resources_button;
        [GtkChild] private unowned Gtk.ToggleButton preview_toggle_button;
        [GtkChild] private unowned Gtk.ToggleButton search_toggle_button;
        [GtkChild] private unowned Gtk.Revealer search_revealer;
        [GtkChild] private unowned Gtk.SearchEntry search_entry;
        [GtkChild] private unowned Gtk.Label search_match_label;
        [GtkChild] private unowned Gtk.Button search_prev_button;
        [GtkChild] private unowned Gtk.Button search_next_button;
        [GtkChild] private unowned Gtk.ToggleButton search_case_button;
        [GtkChild] private unowned Gtk.ToggleButton search_regex_button;
        [GtkChild] private unowned Gtk.ToggleButton replace_toggle_button;
        [GtkChild] private unowned Gtk.Button search_close_button;
        [GtkChild] private unowned Gtk.Entry replace_entry;
        [GtkChild] private unowned Gtk.Button replace_button;
        [GtkChild] private unowned Gtk.Button replace_all_button;
        [GtkChild] private unowned Gtk.ScrolledWindow editor_scroll;
        [GtkChild] private unowned GtkSource.View source_view;
        [GtkChild] private unowned Gtk.Label word_count_label;
        [GtkChild] private unowned Gtk.Label cursor_pos_label;
        [GtkChild] private unowned Gtk.MenuButton spell_menu_button;
        [GtkChild] private unowned Gtk.Label spell_status_label;
        [GtkChild] private unowned DocsPane docs_pane;
        [GtkChild] private unowned PreviewPane preview_pane;

        private GLib.Settings settings;
        private RecentFilesPopover recent_popover;
        private ResourceManager resource_manager;
        private ResourcesPopover resources_popover;
        private GtkSource.Buffer source_buffer;
        private GtkSource.CompletionWords words_provider;
        private GtkSource.CompletionSnippets snippets_provider;
        private TypstCompletionProvider typst_provider;
        private bool completion_providers_active = false;

        private MultiSpellChecker spell_checker;
        private SpellLanguagePopover spell_popover;
        private GtkSource.AnnotationProvider diagnostic_annotations;
        private GtkSource.SearchSettings search_settings;
        private GtkSource.SearchContext search_context;
        private Gtk.CssProvider font_css_provider;

        private TypstCompiler compiler;
        private Cancellable? compile_cancellable = null;
        private uint compile_timeout_id = 0;
        private uint word_count_timeout_id = 0;
        private int total_prose_words = 0;
        private int total_prose_chars = 0;

        private File? current_file = null;
        private bool allow_close_without_prompt = false;
        private bool syncing_docs_toggle = false;
        private bool syncing_preview_toggle = false;

        private const string STARTER_DOCUMENT = """#set page(paper: "a4", margin: 2.2cm, numbering: "1 / 1")
#set text(size: 11pt, lang: "en")
#set heading(numbering: "1.1")

= Welcome to Galley <sec-welcome>

*Galley* is a native GNOME split-view editor for *Typst* documents. Browse the Typst documentation on the left, edit source in the center, and watch the live PDF preview update on the right.

== Key Features

- *Documentation Browser:* Browse the official Typst documentation (`F1`) right alongside your code.
- *External Resources:* Manage project images and LaTeX `.bib` / Hayagriva `.yml` citation sources from the toolbar (`Ctrl+Shift+R`).
- *Syntax Highlighting:* Full Typst markup, code, raw blocks, and math highlighting via `GtkSourceView 5`.
- *Auto-Completion:* Type `#` for Typst functions and keywords, `@` for document labels and bibliography citations like @sec-welcome, or trigger built-in snippets (`figure`, `table`, `eq`, `callout`).
- *Spell Checking:* Multi-language spell checking (e.g. English + German simultaneously) skipping code and math blocks, with prose-only word counting in the status bar.
- *Live Preview:* Hardware-accelerated PDF rendering powered by GNOME Papers.

== Mathematics <sec-math>

Inline equations such as $E = m c^2$ flow naturally with text, while display equations stand out cleanly:

$
  integral_(-infinity)^(infinity) e^(-x^2) dif x = sqrt(pi)
$ <eq-gaussian>

As shown in @eq-gaussian, Typst makes mathematical typesetting concise and readable.

== Structured Tables

#table(
  columns: (auto, 1fr, 1fr),
  inset: 8pt,
  align: horizon,
  table.header([*Shortcut*], [*Action*], [*Description*]),
  [`Ctrl+S`], [Save], [Save the current `.typ` document],
  [`Ctrl+Shift+R`], [Resources], [Manage images and BibTeX / YAML citations],
  [`Ctrl+E`], [Export PDF], [Compile and export a PDF file],
  [`Ctrl+F`], [Find], [Search and replace in the buffer],
  [`F1`], [Toggle Docs], [Show or hide the Typst documentation pane],
  [`F9`], [Toggle Preview], [Show or hide the live preview pane],
)
""";

        static construct {
            typeof (DocsPane).ensure ();
            typeof (PreviewPane).ensure ();
        }

        public Window (Application app, GLib.Settings settings, File? initial_file = null) {
            Object (application: app);
            this.settings = settings;

            setup_actions ();
            setup_recent_files ();
            setup_editor ();
            setup_preview ();
            setup_completion ();
            setup_resources ();
            setup_spell_checking ();
            setup_statusbar ();
            setup_search ();
            setup_settings ();
            setup_window_chrome ();

            if (initial_file != null) {
                load_file_async.begin (initial_file);
            } else {
                load_starter_document ();
            }
        }

        private void setup_actions () {
            var entries = new ActionEntry[] {
                { "new", on_new_document },
                { "open", on_open_document },
                { "open-recent", on_open_recent },
                { "save", on_save_document },
                { "save-as", on_save_as_document },
                { "export-pdf", on_export_pdf },
                { "resources", on_open_resources },
                { "find", on_find },
                { "replace", on_replace },
                { "toggle-docs", on_toggle_docs },
                { "toggle-preview", on_toggle_preview },
                { "spell-languages", on_spell_languages },
                { "zoom-in", () => preview_pane.zoom_in () },
                { "zoom-out", () => preview_pane.zoom_out () },
                { "zoom-fit-width", () => apply_and_save_sizing_mode ("fit-width") },
                { "zoom-fit-page", () => apply_and_save_sizing_mode ("fit-page") },
                { "zoom-automatic", () => apply_and_save_sizing_mode ("automatic") },
                { "close-window", () => close () }
            };
            add_action_entries (entries, this);
        }

        private void popdown_transient_menus () {
            open_button.popdown ();
            resources_button.popdown ();
            spell_menu_button.popdown ();
        }

        private void on_open_resources () {
            popdown_transient_menus ();
            resources_button.popup ();
        }

        private void on_spell_languages () {
            popdown_transient_menus ();
            spell_menu_button.popup ();
        }

        private void setup_recent_files () {
            recent_popover = new RecentFilesPopover (settings);
            recent_popover.file_selected.connect ((file) => {
                open_specific_file_async.begin (file);
            });
            open_button.popover = recent_popover;
        }

        private void setup_resources () {
            resource_manager = new ResourceManager (compiler.get_staging_dir ());
            typst_provider.set_resource_manager (resource_manager);

            resources_popover = new ResourcesPopover (resource_manager, source_buffer);
            resources_popover.insert_figure.connect (insert_figure_at_cursor);
            resources_popover.insert_image.connect (insert_image_at_cursor);
            resources_popover.insert_bibliography.connect (insert_bibliography_at_cursor);
            resources_popover.insert_citation.connect (insert_citation_at_cursor);
            resources_popover.toast_requested.connect (show_toast);

            resources_button.popover = resources_popover;
        }

        private static string escape_typst_string_literal (string s) {
            return s.replace ("\\", "\\\\").replace ("\"", "\\\"");
        }

        private void insert_snippet_at_cursor (string snippet) {
            Gtk.TextIter start, end;
            bool has_sel = source_buffer.get_selection_bounds (out start, out end);

            source_buffer.begin_user_action ();
            if (has_sel) {
                source_buffer.delete (ref start, ref end);
            }
            source_buffer.insert (ref start, snippet, -1);
            source_buffer.place_cursor (start);
            source_buffer.end_user_action ();

            source_view.scroll_mark_onscreen (source_buffer.get_insert ());
            source_view.grab_focus ();
        }

        private void insert_figure_at_cursor (string rel_path) {
            string escaped = escape_typst_string_literal (rel_path);
            Gtk.TextIter start, end;
            bool has_sel = source_buffer.get_selection_bounds (out start, out end);

            source_buffer.begin_user_action ();
            if (has_sel) {
                source_buffer.delete (ref start, ref end);
            }

            string prefix = (!start.starts_line ()) ? "\n" : "";
            string before_caption = "%s#figure(\n  image(\"%s\", width: 80%%),\n  caption: [".printf (
                prefix,
                escaped
            );
            string after_caption = "],\n)\n";

            source_buffer.insert (ref start, before_caption, -1);
            int caption_offset = start.get_offset ();
            source_buffer.insert (ref start, after_caption, -1);

            Gtk.TextIter caption_iter;
            source_buffer.get_iter_at_offset (out caption_iter, caption_offset);
            source_buffer.place_cursor (caption_iter);
            source_buffer.end_user_action ();

            source_view.scroll_mark_onscreen (source_buffer.get_insert ());
            source_view.grab_focus ();
        }

        private void insert_image_at_cursor (string rel_path) {
            string snippet = "#image(\"%s\")".printf (escape_typst_string_literal (rel_path));
            insert_snippet_at_cursor (snippet);
        }

        private void insert_bibliography_at_cursor (string rel_path) {
            string escaped = escape_typst_string_literal (rel_path);
            Gtk.TextIter start, end;
            bool has_sel = source_buffer.get_selection_bounds (out start, out end);

            source_buffer.begin_user_action ();
            if (has_sel) {
                source_buffer.delete (ref start, ref end);
            }

            string prefix = (!start.starts_line ()) ? "\n" : "";
            string text = "%s#bibliography(\"%s\")\n".printf (prefix, escaped);
            source_buffer.insert (ref start, text, -1);
            source_buffer.place_cursor (start);
            source_buffer.end_user_action ();

            source_view.scroll_mark_onscreen (source_buffer.get_insert ());
            source_view.grab_focus ();
        }

        private void insert_citation_at_cursor (CitationEntry entry) {
            Gtk.TextIter start, end;
            bool has_sel = source_buffer.get_selection_bounds (out start, out end);

            source_buffer.begin_user_action ();
            if (has_sel) {
                source_buffer.delete (ref start, ref end);
            }

            // Avoid double `@@key` if the user already typed `@` before opening the menu
            if (!start.starts_line ()) {
                Gtk.TextIter prev = start;
                prev.backward_char ();
                if (prev.get_char () == '@') {
                    source_buffer.delete (ref prev, ref start);
                    start = prev;
                }
            }

            source_buffer.insert (ref start, entry.get_typst_citation_expr (), -1);
            source_buffer.place_cursor (start);
            source_buffer.end_user_action ();

            source_view.scroll_mark_onscreen (source_buffer.get_insert ());
            source_view.grab_focus ();
        }

        private void on_open_recent () {
            popdown_transient_menus ();
            open_button.popup ();
        }

        private async void open_specific_file_async (File file) {
            if (current_file != null && current_file.equal (file) && !source_buffer.get_modified ()) {
                source_view.grab_focus ();
                return;
            }
            if (!(yield prompt_save_if_modified_async ())) {
                return;
            }
            yield load_file_async (file);
        }

        private void setup_editor () {
            source_buffer = new GtkSource.Buffer (null);
            source_buffer.highlight_syntax = true;
            source_buffer.highlight_matching_brackets = true;

            var lang_manager = GtkSource.LanguageManager.get_default ();
            var typst_lang = lang_manager.get_language ("typst");
            if (typst_lang != null) {
                source_buffer.language = typst_lang;
            } else {
                warning ("Could not locate 'typst' GtkSourceView language definition");
            }

            source_view.buffer = source_buffer;
            setup_editor_overscroll ();

            // Inline compiler diagnostic annotations (GtkSourceView >= 5.18)
            diagnostic_annotations = new GtkSource.AnnotationProvider ();
            source_view.get_annotations ().add_provider (diagnostic_annotations);

            // Custom font CSS provider attached to the display
            font_css_provider = new Gtk.CssProvider ();
            var display = Gdk.Display.get_default ();
            if (display != null) {
                Gtk.StyleContext.add_provider_for_display (
                    display,
                    font_css_provider,
                    Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
                );
            }

            // Update window title when modified flag changes
            source_buffer.modified_changed.connect (() => {
                update_title ();
            });

            // Trigger debounced live compilation and prose word count on edits
            source_buffer.changed.connect (() => {
                ensure_assistant_min_sizes (source_view);
                schedule_word_count (100);
                schedule_compile (280);
            });

            // Sync syntax style scheme with AdwStyleManager dark/light changes
            Adw.StyleManager.get_default ().notify["dark"].connect (() => {
                apply_style_scheme ();
            });
        }

        private void setup_editor_overscroll () {
            // Allow scrolling at least 3/4 of a viewport height past the last line
            var vadj = editor_scroll.vadjustment;
            if (vadj != null) {
                vadj.notify["page-size"].connect (update_editor_overscroll);
            }
            editor_scroll.notify["vadjustment"].connect (() => {
                var new_vadj = editor_scroll.vadjustment;
                if (new_vadj != null) {
                    new_vadj.notify["page-size"].connect (update_editor_overscroll);
                }
                update_editor_overscroll ();
            });
            update_editor_overscroll ();
        }

        private void update_editor_overscroll () {
            var vadj = editor_scroll.vadjustment;
            double page_size = (vadj != null) ? vadj.page_size : 0.0;
            int margin = int.max (18, (int) Math.ceil (page_size * 0.75));
            if (source_view.bottom_margin != margin) {
                source_view.bottom_margin = margin;
            }
        }

        private void setup_completion () {
            var completion = source_view.get_completion ();
            completion.select_on_show = true;
            completion.show_icons = true;
            completion.page_size = 10;

            completion.show.connect (() => ensure_assistant_min_sizes (source_view));
            completion.hide.connect (() => ensure_assistant_min_sizes (source_view));

            snippets_provider = new GtkSource.CompletionSnippets ();
            snippets_provider.title = "Snippets";
            snippets_provider.priority = 300;

            typst_provider = new TypstCompletionProvider ();

            words_provider = new GtkSource.CompletionWords ("Document Words");
            words_provider.minimum_word_size = 3;
            words_provider.priority = 100;
            words_provider.register (source_buffer);

            update_completion_enabled ();
            ensure_assistant_min_sizes (source_view);
        }

        private void ensure_assistant_min_sizes (Gtk.Widget root) {
            // Guarantee a non-zero programmatic minimum size on GtkSourceAssistant
            // popovers even if ~/.config/gtk-4.0/gtk.css overrides `popover { min-width: 0; }`,
            // preventing `gdk_popup_present: assertion 'width > 0' failed` on reopen.
            var child = root.get_first_child ();
            while (child != null) {
                if (child is Gtk.Popover) {
                    if (child.width_request < 1 || child.height_request < 1) {
                        if (child.has_css_class ("completion")) {
                            child.set_size_request (160, 28);
                        } else {
                            child.set_size_request (120, 24);
                        }
                    }
                    ensure_assistant_min_sizes (child);
                } else if (root is Gtk.Popover) {
                    ensure_assistant_min_sizes (child);
                }
                child = child.get_next_sibling ();
            }
        }

        private void update_completion_enabled () {
            bool enabled = settings.get_boolean ("auto-completion");
            var completion = source_view.get_completion ();

            if (enabled && !completion_providers_active) {
                completion.add_provider (snippets_provider);
                completion.add_provider (typst_provider);
                completion.add_provider (words_provider);
                completion_providers_active = true;
            } else if (!enabled && completion_providers_active) {
                completion.remove_provider (snippets_provider);
                completion.remove_provider (typst_provider);
                completion.remove_provider (words_provider);
                completion_providers_active = false;
            }

            source_view.enable_snippets = enabled;
        }

        private void setup_spell_checking () {
            spell_checker = new MultiSpellChecker (source_view, source_buffer, settings);
            spell_popover = new SpellLanguagePopover (spell_checker, settings);
            spell_menu_button.popover = spell_popover;

            spell_checker.changed.connect (update_spell_status_button);
            update_spell_status_button ();
        }

        private void update_spell_status_button () {
            spell_status_label.label = spell_checker.get_status_label ();
            spell_menu_button.tooltip_text = spell_checker.get_status_tooltip ();
        }

        private void setup_statusbar () {
            source_buffer.cursor_moved.connect (() => {
                update_cursor_position ();
                if (source_buffer.has_selection) {
                    render_word_count_label ();
                }
            });

            source_buffer.notify["has-selection"].connect (() => {
                render_word_count_label ();
            });

            update_cursor_position ();
            recompute_total_word_count ();
        }

        private void update_cursor_position () {
            Gtk.TextIter cursor;
            source_buffer.get_iter_at_mark (out cursor, source_buffer.get_insert ());
            int line = cursor.get_line () + 1;
            int col = cursor.get_line_offset () + 1;
            cursor_pos_label.label = "Ln %d, Col %d".printf (line, col);
        }

        private void schedule_word_count (uint delay_ms) {
            if (word_count_timeout_id != 0) {
                Source.remove (word_count_timeout_id);
                word_count_timeout_id = 0;
            }
            word_count_timeout_id = Timeout.add (delay_ms, () => {
                word_count_timeout_id = 0;
                recompute_total_word_count ();
                return Source.REMOVE;
            });
        }

        private void recompute_total_word_count () {
            if (word_count_timeout_id != 0) {
                Source.remove (word_count_timeout_id);
                word_count_timeout_id = 0;
            }

            Gtk.TextIter start, end;
            source_buffer.get_bounds (out start, out end);
            total_prose_words = TextStats.count_prose_words (
                source_buffer,
                start,
                end,
                out total_prose_chars
            );
            render_word_count_label ();
        }

        private void render_word_count_label () {
            Gtk.TextIter sel_start, sel_end;
            if (source_buffer.get_selection_bounds (out sel_start, out sel_end) &&
                sel_start.compare (sel_end) < 0) {
                int sel_chars = 0;
                int sel_words = TextStats.count_prose_words (
                    source_buffer,
                    sel_start,
                    sel_end,
                    out sel_chars
                );
                word_count_label.label = "%d / %d %s".printf (
                    sel_words,
                    total_prose_words,
                    total_prose_words == 1 ? "word" : "words"
                );
                word_count_label.tooltip_text =
                    "%d selected text %s (%d chars) · %d total text %s (%d chars)\nExcludes Typst code, variables, function calls, math, and comments".printf (
                        sel_words,
                        sel_words == 1 ? "word" : "words",
                        sel_chars,
                        total_prose_words,
                        total_prose_words == 1 ? "word" : "words",
                        total_prose_chars
                    );
                return;
            }

            word_count_label.label = "%d %s".printf (
                total_prose_words,
                total_prose_words == 1 ? "word" : "words"
            );
            word_count_label.tooltip_text =
                "%d text %s · %d text %s\nExcludes Typst code, variables, function calls, math, and comments".printf (
                    total_prose_words,
                    total_prose_words == 1 ? "word" : "words",
                    total_prose_chars,
                    total_prose_chars == 1 ? "character" : "characters"
                );
        }

        private void setup_search () {
            search_settings = new GtkSource.SearchSettings ();
            search_settings.wrap_around = true;

            search_context = new GtkSource.SearchContext (source_buffer, search_settings);
            search_context.highlight = true;

            search_toggle_button.bind_property (
                "active",
                search_revealer,
                "reveal-child",
                BindingFlags.SYNC_CREATE | BindingFlags.BIDIRECTIONAL
            );

            search_toggle_button.toggled.connect (() => {
                if (search_toggle_button.active) {
                    search_entry.grab_focus ();
                    search_entry.select_region (0, -1);
                } else {
                    search_settings.search_text = "";
                    source_view.grab_focus ();
                }
            });

            search_entry.search_changed.connect (() => {
                search_settings.search_text = search_entry.text;
                if (search_entry.text.length > 0) {
                    search_forward_from_cursor (false);
                } else {
                    update_search_match_label ();
                }
            });

            search_entry.activate.connect (() => {
                search_forward_from_cursor (true);
            });

            search_entry.stop_search.connect (() => {
                close_search_bar ();
            });

            var search_key = new Gtk.EventControllerKey ();
            search_key.key_pressed.connect ((keyval, keycode, state) => {
                if (keyval == Gdk.Key.Escape) {
                    close_search_bar ();
                    return true;
                }
                if ((keyval == Gdk.Key.Return || keyval == Gdk.Key.KP_Enter) &&
                    (state & Gdk.ModifierType.SHIFT_MASK) != 0) {
                    search_backward_from_cursor ();
                    return true;
                }
                return false;
            });
            search_entry.add_controller (search_key);

            var replace_key = new Gtk.EventControllerKey ();
            replace_key.key_pressed.connect ((keyval, keycode, state) => {
                if (keyval == Gdk.Key.Escape) {
                    close_search_bar ();
                    return true;
                }
                return false;
            });
            replace_entry.add_controller (replace_key);

            search_next_button.clicked.connect (() => search_forward_from_cursor (true));
            search_prev_button.clicked.connect (() => search_backward_from_cursor ());
            search_close_button.clicked.connect (() => close_search_bar ());

            search_case_button.toggled.connect (() => {
                search_settings.case_sensitive = search_case_button.active;
            });
            search_regex_button.toggled.connect (() => {
                search_settings.regex_enabled = search_regex_button.active;
            });

            replace_button.clicked.connect (on_replace_current);
            replace_all_button.clicked.connect (on_replace_all);
            replace_entry.activate.connect (on_replace_current);

            search_context.notify["occurrences-count"].connect (() => {
                update_search_match_label ();
            });
        }

        private void setup_preview () {
            compiler = new TypstCompiler ();

            preview_pane.jump_to_diagnostic.connect ((line, column) => {
                jump_to_line (line, column);
            });

            preview_pane.invert_colors_toggled.connect ((inverted) => {
                if (settings.get_boolean ("invert-preview-colors") != inverted) {
                    settings.set_boolean ("invert-preview-colors", inverted);
                }
            });
        }

        private void setup_settings () {
            int win_width = settings.get_int ("window-width");
            int win_height = settings.get_int ("window-height");

            set_default_size (win_width, win_height);
            if (settings.get_boolean ("window-maximized")) {
                maximize ();
            }

            // Restore left documentation split divider position
            int saved_docs_pos = settings.get_int ("docs-split-position");
            docs_paned.position = (saved_docs_pos > 0) ? saved_docs_pos : 360;

            bool show_docs = settings.get_boolean ("show-docs");
            syncing_docs_toggle = true;
            docs_toggle_button.active = show_docs;
            docs_pane.visible = show_docs;
            syncing_docs_toggle = false;
            if (show_docs) {
                docs_pane.ensure_loaded ();
            }

            // Restore editor / preview split divider position
            int saved_pos = settings.get_int ("split-position");
            if (saved_pos > 0) {
                paned.position = saved_pos;
            } else {
                int remaining = show_docs ? int.max (600, win_width - docs_paned.position) : win_width;
                paned.position = remaining / 2;
            }

            bool show_preview = settings.get_boolean ("show-preview");
            syncing_preview_toggle = true;
            preview_toggle_button.active = show_preview;
            preview_pane.visible = show_preview;
            syncing_preview_toggle = false;

            settings.bind ("show-line-numbers", source_view, "show-line-numbers", SettingsBindFlags.GET);
            settings.bind ("highlight-current-line", source_view, "highlight-current-line", SettingsBindFlags.GET);
            settings.bind ("insert-spaces", source_view, "insert-spaces-instead-of-tabs", SettingsBindFlags.GET);

            apply_wrap_mode ();
            apply_tab_width ();
            apply_font ();
            apply_style_scheme ();
            preview_pane.set_inverted_colors (settings.get_boolean ("invert-preview-colors"));
            preview_pane.apply_sizing_mode (settings.get_string ("preview-sizing-mode"));

            settings.changed["wrap-text"].connect (apply_wrap_mode);
            settings.changed["tab-width"].connect (apply_tab_width);
            settings.changed["use-system-font"].connect (apply_font);
            settings.changed["custom-font"].connect (apply_font);
            settings.changed["style-scheme"].connect (apply_style_scheme);
            settings.changed["auto-completion"].connect (update_completion_enabled);
            settings.changed["invert-preview-colors"].connect (() => {
                preview_pane.set_inverted_colors (settings.get_boolean ("invert-preview-colors"));
            });
            settings.changed["preview-sizing-mode"].connect (() => {
                preview_pane.apply_sizing_mode (settings.get_string ("preview-sizing-mode"));
            });
        }

        private void setup_window_chrome () {
            // Follow Libadwaita Split Header Bar HIG across all 3 panes:
            // - Leftmost visible pane in wide mode owns start title buttons.
            // - Rightmost visible pane in wide mode owns end title buttons.
            docs_toggle_button.toggled.connect (() => {
                if (syncing_docs_toggle) {
                    return;
                }
                bool active = docs_toggle_button.active;
                if (active) {
                    docs_pane.ensure_loaded ();
                }
                if (multi_layout.layout_name == "narrow") {
                    docs_pane.visible = true;
                    if (active) {
                        narrow_split_view.show_sidebar = false;
                    }
                    narrow_docs_split_view.show_sidebar = active;
                } else {
                    docs_pane.visible = active;
                    settings.set_boolean ("show-docs", active);
                }
                update_split_header_buttons ();
            });

            preview_toggle_button.toggled.connect (() => {
                if (syncing_preview_toggle) {
                    return;
                }
                bool active = preview_toggle_button.active;
                if (multi_layout.layout_name == "narrow") {
                    preview_pane.visible = true;
                    if (active) {
                        narrow_docs_split_view.show_sidebar = false;
                    }
                    narrow_split_view.show_sidebar = active;
                } else {
                    preview_pane.visible = active;
                    settings.set_boolean ("show-preview", active);
                }
                update_split_header_buttons ();
            });

            narrow_docs_split_view.notify["show-sidebar"].connect (() => {
                if (multi_layout.layout_name == "narrow") {
                    syncing_docs_toggle = true;
                    docs_toggle_button.active = narrow_docs_split_view.show_sidebar;
                    syncing_docs_toggle = false;
                }
            });

            narrow_split_view.notify["show-sidebar"].connect (() => {
                if (multi_layout.layout_name == "narrow") {
                    syncing_preview_toggle = true;
                    preview_toggle_button.active = narrow_split_view.show_sidebar;
                    syncing_preview_toggle = false;
                }
            });

            multi_layout.notify["layout-name"].connect (() => {
                syncing_docs_toggle = true;
                syncing_preview_toggle = true;
                if (multi_layout.layout_name == "narrow") {
                    docs_pane.visible = true;
                    preview_pane.visible = true;
                    narrow_docs_split_view.show_sidebar = false;
                    narrow_split_view.show_sidebar = false;
                    docs_toggle_button.active = false;
                    preview_toggle_button.active = false;
                } else {
                    bool want_docs = settings.get_boolean ("show-docs");
                    bool want_preview = settings.get_boolean ("show-preview");
                    docs_pane.visible = want_docs;
                    preview_pane.visible = want_preview;
                    docs_toggle_button.active = want_docs;
                    preview_toggle_button.active = want_preview;
                    if (want_docs) {
                        docs_pane.ensure_loaded ();
                    }
                }
                syncing_docs_toggle = false;
                syncing_preview_toggle = false;
                update_split_header_buttons ();
            });

            update_split_header_buttons ();
            close_request.connect (on_close_request);
        }

        private void update_split_header_buttons () {
            bool wide = multi_layout.layout_name != "narrow";
            bool docs_side_by_side = wide && docs_pane.visible;
            bool preview_side_by_side = wide && preview_pane.visible;

            docs_pane.header_bar.show_start_title_buttons = docs_side_by_side;
            docs_pane.header_bar.show_end_title_buttons = false;

            editor_header_bar.show_start_title_buttons = !docs_side_by_side;
            editor_header_bar.show_end_title_buttons = !preview_side_by_side;

            preview_pane.header_bar.show_start_title_buttons = false;
            preview_pane.header_bar.show_end_title_buttons = preview_side_by_side;
        }

        private void apply_wrap_mode () {
            source_view.wrap_mode = settings.get_boolean ("wrap-text")
                ? Gtk.WrapMode.WORD_CHAR
                : Gtk.WrapMode.NONE;
        }

        private void apply_tab_width () {
            source_view.tab_width = settings.get_uint ("tab-width");
        }

        private void apply_font () {
            if (settings.get_boolean ("use-system-font")) {
                font_css_provider.load_from_string ("");
                return;
            }

            string font_str = settings.get_string ("custom-font");
            var desc = Pango.FontDescription.from_string (font_str);
            string family = desc.get_family () ?? "Monospace";
            double size_pt = desc.get_size () / (double) Pango.SCALE;
            if (size_pt <= 0) {
                size_pt = 11.0;
            }

            int weight = (int) desc.get_weight ();
            string style = "normal";
            if (desc.get_style () == Pango.Style.ITALIC) {
                style = "italic";
            } else if (desc.get_style () == Pango.Style.OBLIQUE) {
                style = "oblique";
            }

            string css = ".editor-view { font-family: \"%s\"; font-size: %.1fpt; font-weight: %d; font-style: %s; }".printf (
                family.replace ("\"", "\\\""),
                size_pt,
                weight,
                style
            );
            font_css_provider.load_from_string (css);
        }

        private void apply_style_scheme () {
            var manager = GtkSource.StyleSchemeManager.get_default ();
            string pref = settings.get_string ("style-scheme");
            GtkSource.StyleScheme? scheme = null;

            if (pref.length > 0) {
                scheme = manager.get_scheme (pref);
            }

            if (scheme == null) {
                bool dark = Adw.StyleManager.get_default ().dark;
                scheme = manager.get_scheme (dark ? "Adwaita-dark" : "Adwaita");
            }

            source_buffer.style_scheme = scheme;
        }

        private void apply_and_save_sizing_mode (string mode_name) {
            settings.set_string ("preview-sizing-mode", mode_name);
            preview_pane.apply_sizing_mode (mode_name);
        }

        private void load_starter_document () {
            current_file = null;
            resource_manager.set_project_context (compiler.get_staging_dir (), null);
            source_buffer.begin_irreversible_action ();
            source_buffer.text = STARTER_DOCUMENT;
            source_buffer.end_irreversible_action ();
            source_buffer.set_modified (false);

            Gtk.TextIter start;
            source_buffer.get_start_iter (out start);
            source_buffer.place_cursor (start);

            update_title ();
            recompute_total_word_count ();
            spell_checker.invalidate_all ();
            schedule_compile (50);
        }

        private void update_title () {
            string name = (current_file != null)
                ? (current_file.get_basename () ?? "Untitled.typ")
                : "Untitled.typ";
            bool modified = source_buffer.get_modified ();

            window_title.title = modified ? "• %s".printf (name) : name;

            if (current_file != null) {
                var parent = current_file.get_parent ();
                window_title.subtitle = (parent != null) ? (parent.get_path () ?? "") : "";
            } else {
                window_title.subtitle = "Draft";
            }

            this.title = "%s — Galley".printf (window_title.title);
        }

        private string get_buffer_text () {
            Gtk.TextIter start, end;
            source_buffer.get_bounds (out start, out end);
            return source_buffer.get_text (start, end, true);
        }

        private string? get_document_root_dir () {
            if (current_file == null) {
                return null;
            }
            var parent = current_file.get_parent ();
            return (parent != null) ? parent.get_path () : null;
        }

        // --- Live Compilation ---

        private void schedule_compile (uint delay_ms) {
            if (compile_timeout_id != 0) {
                Source.remove (compile_timeout_id);
                compile_timeout_id = 0;
            }

            compile_timeout_id = Timeout.add (delay_ms, () => {
                compile_timeout_id = 0;
                trigger_compile_async.begin ();
                return Source.REMOVE;
            });
        }

        private async void trigger_compile_async () {
            if (!TypstCompiler.is_available ()) {
                preview_pane.set_typst_missing ();
                return;
            }

            if (compile_cancellable != null) {
                compile_cancellable.cancel ();
            }
            var cancellable = new Cancellable ();
            compile_cancellable = cancellable;

            string source = get_buffer_text ();
            string? root_dir = get_document_root_dir ();

            preview_pane.set_compiling (true);

            try {
                var result = yield compiler.compile_async (source, root_dir, cancellable);
                if (compile_cancellable != cancellable) {
                    return;
                }

                preview_pane.set_compiling (false);
                update_inline_diagnostics (result.diagnostics);

                if (result.success && result.pdf_path != null) {
                    preview_pane.clear_diagnostics ();
                    preview_pane.load_pdf (result.pdf_path);
                } else {
                    preview_pane.show_diagnostics (result.diagnostics);
                }
            } catch (IOError.CANCELLED e) {
                // Superseded by newer edit
            } catch (Error e) {
                if (compile_cancellable == cancellable) {
                    preview_pane.set_compiling (false);
                    var diags = new GenericArray<TypstDiagnostic> ();
                    diags.add (new TypstDiagnostic (1, 1, true, e.message));
                    preview_pane.show_diagnostics (diags);
                }
            }
        }

        private void update_inline_diagnostics (GenericArray<TypstDiagnostic> diagnostics) {
            diagnostic_annotations.remove_all ();

            int line_count = source_buffer.get_line_count ();
            for (int i = 0; i < diagnostics.length; i++) {
                var d = diagnostics[i];
                int zero_line = (d.line - 1).clamp (0, int.max (0, line_count - 1));
                var style = d.is_error
                    ? GtkSource.AnnotationStyle.ERROR
                    : GtkSource.AnnotationStyle.WARNING;
                var icon = new ThemedIcon (
                    d.is_error ? "dialog-error-symbolic" : "dialog-warning-symbolic"
                );
                var annotation = new GtkSource.Annotation (d.message, icon, zero_line, style);
                diagnostic_annotations.add_annotation (annotation);
            }
        }

        private void jump_to_line (int line, int column) {
            int zero_line = int.max (0, line - 1);
            int zero_col = int.max (0, column - 1);

            Gtk.TextIter iter;
            source_buffer.get_iter_at_line_offset (out iter, zero_line, 0);
            int chars_in_line = iter.get_chars_in_line ();
            if (zero_col < chars_in_line) {
                iter.set_line_offset (zero_col);
            }

            source_buffer.place_cursor (iter);
            source_view.scroll_to_iter (iter, 0.25, true, 0.0, 0.5);
            source_view.grab_focus ();
        }

        // --- File Operations ---

        public async void load_file_async (File file) {
            try {
                uint8[] contents;
                yield file.load_contents_async (null, out contents, null);

                string text = (string) contents;
                if (!text.validate ()) {
                    show_toast ("File is not valid UTF-8 text.");
                    return;
                }

                current_file = file;
                recent_popover.record_file (file);
                resource_manager.set_project_context (
                    get_document_root_dir () ?? compiler.get_staging_dir (),
                    file
                );

                source_buffer.begin_irreversible_action ();
                source_buffer.text = text;
                source_buffer.end_irreversible_action ();
                source_buffer.set_modified (false);

                Gtk.TextIter start;
                source_buffer.get_start_iter (out start);
                source_buffer.place_cursor (start);

                update_title ();
                recompute_total_word_count ();
                spell_checker.invalidate_all ();
                schedule_compile (50);
                source_view.grab_focus ();
            } catch (Error e) {
                show_toast ("Could not open file: %s".printf (e.message));
            }
        }

        private async bool save_to_file_async (File file) {
            try {
                string text = get_buffer_text ();
                yield file.replace_contents_async (
                    text.data,
                    null,
                    false,
                    FileCreateFlags.NONE,
                    null,
                    null
                );

                bool was_draft = (current_file == null);
                current_file = file;
                recent_popover.record_file (file);

                string? doc_root = get_document_root_dir ();
                if (doc_root != null) {
                    if (was_draft) {
                        resource_manager.migrate_staged_to_directory (
                            compiler.get_staging_dir (),
                            doc_root,
                            file
                        );
                    } else {
                        resource_manager.set_project_context (doc_root, file);
                    }
                }

                source_buffer.set_modified (false);
                update_title ();
                if (was_draft) {
                    schedule_compile (50);
                }
                show_toast ("Saved %s".printf (file.get_basename () ?? "document"));
                return true;
            } catch (Error e) {
                show_toast ("Could not save file: %s".printf (e.message));
                return false;
            }
        }

        private async bool prompt_save_if_modified_async () {
            if (!source_buffer.get_modified ()) {
                return true;
            }

            var dialog = new Adw.AlertDialog (
                "Save Changes?",
                "The current document has unsaved changes. Changes that are not saved will be permanently lost."
            );
            dialog.add_response ("cancel", "_Cancel");
            dialog.add_response ("discard", "_Discard");
            dialog.add_response ("save", "_Save");
            dialog.set_response_appearance ("discard", Adw.ResponseAppearance.DESTRUCTIVE);
            dialog.set_response_appearance ("save", Adw.ResponseAppearance.SUGGESTED);
            dialog.default_response = "save";
            dialog.close_response = "cancel";

            string response = yield dialog.choose (this, null);
            if (response == "discard") {
                return true;
            }
            if (response == "save") {
                if (current_file != null) {
                    return yield save_to_file_async (current_file);
                } else {
                    return yield save_as_async ();
                }
            }
            return false;
        }

        private void on_new_document () {
            new_document_async.begin ();
        }

        private async void new_document_async () {
            if (!(yield prompt_save_if_modified_async ())) {
                return;
            }
            current_file = null;
            resource_manager.set_project_context (compiler.get_staging_dir (), null);
            source_buffer.begin_irreversible_action ();
            source_buffer.text = "";
            source_buffer.end_irreversible_action ();
            source_buffer.set_modified (false);
            diagnostic_annotations.remove_all ();
            preview_pane.clear_diagnostics ();
            update_title ();
            recompute_total_word_count ();
            spell_checker.invalidate_all ();
            source_view.grab_focus ();
        }

        private void on_open_document () {
            open_document_async.begin ();
        }

        private async void open_document_async () {
            if (!(yield prompt_save_if_modified_async ())) {
                return;
            }

            var dialog = new Gtk.FileDialog ();
            dialog.title = "Open Typst Document";

            var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
            var typst_filter = new Gtk.FileFilter ();
            typst_filter.name = "Typst Documents (*.typ)";
            typst_filter.add_pattern ("*.typ");
            filters.append (typst_filter);

            var all_filter = new Gtk.FileFilter ();
            all_filter.name = "All Files";
            all_filter.add_pattern ("*");
            filters.append (all_filter);

            dialog.filters = filters;
            dialog.default_filter = typst_filter;

            try {
                File? file = yield dialog.open (this, null);
                if (file != null) {
                    yield load_file_async (file);
                }
            } catch (Gtk.DialogError.DISMISSED e) {
                // User cancelled
            } catch (Error e) {
                show_toast ("Could not open dialog: %s".printf (e.message));
            }
        }

        private void on_save_document () {
            if (current_file != null) {
                save_to_file_async.begin (current_file);
            } else {
                save_as_async.begin ();
            }
        }

        private void on_save_as_document () {
            save_as_async.begin ();
        }

        private async bool save_as_async () {
            var dialog = new Gtk.FileDialog ();
            dialog.title = "Save Typst Document";
            dialog.initial_name = (current_file != null)
                ? (current_file.get_basename () ?? "Untitled.typ")
                : "Untitled.typ";

            var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
            var typst_filter = new Gtk.FileFilter ();
            typst_filter.name = "Typst Documents (*.typ)";
            typst_filter.add_pattern ("*.typ");
            filters.append (typst_filter);
            dialog.filters = filters;
            dialog.default_filter = typst_filter;

            try {
                File? file = yield dialog.save (this, null);
                if (file != null) {
                    return yield save_to_file_async (file);
                }
            } catch (Gtk.DialogError.DISMISSED e) {
                // User cancelled
            } catch (Error e) {
                show_toast ("Could not save file: %s".printf (e.message));
            }
            return false;
        }

        private void on_export_pdf () {
            export_pdf_dialog_async.begin ();
        }

        private async void export_pdf_dialog_async () {
            if (!TypstCompiler.is_available ()) {
                show_toast ("Typst compiler is not installed.");
                return;
            }

            string default_name = "Document.pdf";
            if (current_file != null) {
                string base_name = current_file.get_basename () ?? "Document.typ";
                if (base_name.has_suffix (".typ")) {
                    default_name = base_name.substring (0, base_name.length - 4) + ".pdf";
                } else {
                    default_name = base_name + ".pdf";
                }
            }

            var dialog = new Gtk.FileDialog ();
            dialog.title = "Export PDF";
            dialog.initial_name = default_name;

            var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
            var pdf_filter = new Gtk.FileFilter ();
            pdf_filter.name = "PDF Documents (*.pdf)";
            pdf_filter.add_pattern ("*.pdf");
            filters.append (pdf_filter);
            dialog.filters = filters;
            dialog.default_filter = pdf_filter;

            try {
                File? dest = yield dialog.save (this, null);
                if (dest == null) {
                    return;
                }

                var result = yield compiler.export_pdf_async (
                    get_buffer_text (),
                    get_document_root_dir (),
                    dest,
                    null
                );
                if (result.success) {
                    show_toast ("Exported %s".printf (dest.get_basename () ?? "PDF"));
                } else {
                    show_toast ("Export failed — fix Typst compilation errors first.");
                    preview_pane.show_diagnostics (result.diagnostics);
                }
            } catch (Gtk.DialogError.DISMISSED e) {
                // User cancelled
            } catch (Error e) {
                show_toast ("Export failed: %s".printf (e.message));
            }
        }

        // --- Search & Replace ---

        private void on_find () {
            replace_toggle_button.active = false;
            search_toggle_button.active = true;
            search_entry.grab_focus ();
            search_entry.select_region (0, -1);
        }

        private void on_replace () {
            search_toggle_button.active = true;
            replace_toggle_button.active = true;
            search_entry.grab_focus ();
            search_entry.select_region (0, -1);
        }

        private void close_search_bar () {
            replace_toggle_button.active = false;
            search_toggle_button.active = false;
            source_view.grab_focus ();
        }

        private void search_forward_from_cursor (bool advance_past_selection) {
            Gtk.TextIter start, end;
            source_buffer.get_selection_bounds (out start, out end);
            Gtk.TextIter search_from = advance_past_selection ? end : start;

            Gtk.TextIter match_start, match_end;
            bool wrapped;
            if (search_context.forward (search_from, out match_start, out match_end, out wrapped)) {
                source_buffer.select_range (match_start, match_end);
                source_view.scroll_to_iter (match_start, 0.2, false, 0.0, 0.5);
            }
            update_search_match_label ();
        }

        private void search_backward_from_cursor () {
            Gtk.TextIter start, end;
            source_buffer.get_selection_bounds (out start, out end);

            Gtk.TextIter match_start, match_end;
            bool wrapped;
            if (search_context.backward (start, out match_start, out match_end, out wrapped)) {
                source_buffer.select_range (match_start, match_end);
                source_view.scroll_to_iter (match_start, 0.2, false, 0.0, 0.5);
            }
            update_search_match_label ();
        }

        private void on_replace_current () {
            Gtk.TextIter start, end;
            if (!source_buffer.get_selection_bounds (out start, out end)) {
                search_forward_from_cursor (false);
                return;
            }

            try {
                string replacement = replace_entry.text;
                if (search_context.replace (start, end, replacement, replacement.length)) {
                    search_forward_from_cursor (true);
                } else {
                    search_forward_from_cursor (false);
                }
            } catch (Error e) {
                show_toast ("Replace error: %s".printf (e.message));
            }
        }

        private void on_replace_all () {
            try {
                string replacement = replace_entry.text;
                uint replaced = search_context.replace_all (replacement, replacement.length);
                show_toast ("Replaced %u occurrence%s".printf (replaced, replaced == 1 ? "" : "s"));
            } catch (Error e) {
                show_toast ("Replace error: %s".printf (e.message));
            }
        }

        private void update_search_match_label () {
            if (search_entry.text.length == 0) {
                search_match_label.visible = false;
                return;
            }

            int total = search_context.occurrences_count;
            search_match_label.visible = true;
            if (total <= 0) {
                search_match_label.label = "No results";
                return;
            }

            Gtk.TextIter start, end;
            source_buffer.get_selection_bounds (out start, out end);
            int pos = search_context.get_occurrence_position (start, end);
            if (pos > 0) {
                search_match_label.label = "%d of %d".printf (pos, total);
            } else {
                search_match_label.label = "%d match%s".printf (total, total == 1 ? "" : "s");
            }
        }

        private void on_toggle_docs () {
            docs_toggle_button.active = !docs_toggle_button.active;
        }

        private void on_toggle_preview () {
            preview_toggle_button.active = !preview_toggle_button.active;
        }

        private void show_toast (string message) {
            var toast = new Adw.Toast (message);
            toast.timeout = 3;
            toast_overlay.add_toast (toast);
        }

        private bool on_close_request () {
            if (allow_close_without_prompt) {
                save_window_state ();
                cleanup_resources ();
                return false;
            }

            if (source_buffer.get_modified ()) {
                confirm_close_async.begin ();
                return true;
            }

            save_window_state ();
            cleanup_resources ();
            return false;
        }

        private async void confirm_close_async () {
            if (yield prompt_save_if_modified_async ()) {
                allow_close_without_prompt = true;
                close ();
            }
        }

        private void save_window_state () {
            settings.set_boolean ("window-maximized", is_maximized ());
            if (!is_maximized ()) {
                int width, height;
                get_default_size (out width, out height);
                if (width > 0 && height > 0) {
                    settings.set_int ("window-width", width);
                    settings.set_int ("window-height", height);
                }
            }
            if (multi_layout.layout_name != "narrow") {
                if (docs_pane.visible && docs_paned.position > 0) {
                    settings.set_int ("docs-split-position", docs_paned.position);
                }
                if (preview_pane.visible && paned.position > 0) {
                    settings.set_int ("split-position", paned.position);
                }
            }
        }

        private void cleanup_resources () {
            if (compile_timeout_id != 0) {
                Source.remove (compile_timeout_id);
                compile_timeout_id = 0;
            }
            if (word_count_timeout_id != 0) {
                Source.remove (word_count_timeout_id);
                word_count_timeout_id = 0;
            }
            if (compile_cancellable != null) {
                compile_cancellable.cancel ();
                compile_cancellable = null;
            }
            var display = Gdk.Display.get_default ();
            if (display != null && font_css_provider != null) {
                Gtk.StyleContext.remove_provider_for_display (display, font_css_provider);
            }
            compiler.cleanup ();
        }
    }
}
