namespace Galley {

    public class PreviewPane : Gtk.Box {
        public Adw.HeaderBar header_bar { get; private set; }
        public Pps.DocumentModel document_model { get; private set; }
        public Pps.View pdf_view { get; private set; }

        private Adw.Banner error_banner;
        private Gtk.Stack stack;
        private Gtk.ScrolledWindow scrolled;
        private Gtk.Button prev_page_button;
        private Gtk.Button next_page_button;
        private Gtk.Label page_label;
        private Adw.Spinner compiling_spinner;
        private Gtk.Button zoom_out_button;
        private Gtk.Button zoom_in_button;
        private Gtk.MenuButton zoom_menu_button;
        private Gtk.ToggleButton invert_button;

        private Pps.JobLoad? active_load_job = null;
        private TypstDiagnostic? first_error = null;
        private bool has_loaded_document = false;

        public signal void jump_to_diagnostic (int line, int column);
        public signal void invert_colors_toggled (bool inverted);
        public signal void sizing_mode_changed (string mode_name);

        construct {
            orientation = Gtk.Orientation.VERTICAL;
            hexpand = true;
            vexpand = true;
            width_request = 300;
            add_css_class ("preview-pane");

            document_model = (Pps.DocumentModel) Object.new (typeof (Pps.DocumentModel), "annotation-model", new Pps.AnnotationModel ());
            document_model.set_continuous (true);
            document_model.set_sizing_mode (Pps.SizingMode.FIT_WIDTH);

            var toolbar_view = new Adw.ToolbarView ();
            toolbar_view.hexpand = true;
            toolbar_view.vexpand = true;

            // Right split header bar
            header_bar = new Adw.HeaderBar ();
            header_bar.show_start_title_buttons = false;
            header_bar.show_end_title_buttons = true;
            header_bar.title_widget = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);

            // Start: page navigation + compiling indicator
            var page_nav_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            page_nav_box.add_css_class ("linked");

            prev_page_button = new Gtk.Button.from_icon_name ("go-up-symbolic");
            prev_page_button.tooltip_text = "Previous Page";
            prev_page_button.sensitive = false;
            prev_page_button.clicked.connect (() => {
                pdf_view.previous_page ();
            });

            next_page_button = new Gtk.Button.from_icon_name ("go-down-symbolic");
            next_page_button.tooltip_text = "Next Page";
            next_page_button.sensitive = false;
            next_page_button.clicked.connect (() => {
                pdf_view.next_page ();
            });

            page_nav_box.append (prev_page_button);
            page_nav_box.append (next_page_button);
            header_bar.pack_start (page_nav_box);

            page_label = new Gtk.Label ("—");
            page_label.add_css_class ("dim-label");
            page_label.add_css_class ("page-indicator");
            header_bar.pack_start (page_label);

            compiling_spinner = new Adw.Spinner ();
            compiling_spinner.visible = false;
            compiling_spinner.tooltip_text = "Compiling Typst…";
            header_bar.pack_start (compiling_spinner);

            // End: Export PDF, Invert colors, Zoom controls
            var export_button = new Gtk.Button.from_icon_name ("document-save-as-symbolic");
            export_button.action_name = "win.export-pdf";
            export_button.tooltip_text = "Export PDF (Ctrl+E)";
            header_bar.pack_end (export_button);

            invert_button = new Gtk.ToggleButton ();
            invert_button.icon_name = "weather-clear-night-symbolic";
            invert_button.tooltip_text = "Invert Preview Colors";
            invert_button.toggled.connect (() => {
                bool inv = invert_button.active;
                if (document_model.get_inverted_colors () != inv) {
                    document_model.set_inverted_colors (inv);
                }
                invert_colors_toggled (inv);
            });
            header_bar.pack_end (invert_button);

            var zoom_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            zoom_box.add_css_class ("linked");

            zoom_out_button = new Gtk.Button.from_icon_name ("zoom-out-symbolic");
            zoom_out_button.tooltip_text = "Zoom Out (Ctrl+-)";
            zoom_out_button.clicked.connect (() => {
                zoom_out ();
            });

            var zoom_menu = new GLib.Menu ();
            zoom_menu.append ("Fit Width", "win.zoom-fit-width");
            zoom_menu.append ("Fit Page", "win.zoom-fit-page");
            zoom_menu.append ("Automatic", "win.zoom-automatic");

            zoom_menu_button = new Gtk.MenuButton ();
            zoom_menu_button.label = "Fit Width";
            zoom_menu_button.menu_model = zoom_menu;
            zoom_menu_button.tooltip_text = "Zoom Mode";

            zoom_in_button = new Gtk.Button.from_icon_name ("zoom-in-symbolic");
            zoom_in_button.tooltip_text = "Zoom In (Ctrl++)";
            zoom_in_button.clicked.connect (() => {
                zoom_in ();
            });

            zoom_box.append (zoom_out_button);
            zoom_box.append (zoom_menu_button);
            zoom_box.append (zoom_in_button);
            header_bar.pack_end (zoom_box);

            toolbar_view.add_top_bar (header_bar);

            // Error banner (only visible on compilation errors)
            error_banner = new Adw.Banner ("");
            error_banner.button_label = "Jump to Error";
            error_banner.revealed = false;
            error_banner.button_clicked.connect (() => {
                if (first_error != null) {
                    jump_to_diagnostic (first_error.line, first_error.column);
                }
            });
            toolbar_view.add_top_bar (error_banner);

            // Preview stack
            stack = new Gtk.Stack ();
            stack.transition_type = Gtk.StackTransitionType.CROSSFADE;
            stack.hexpand = true;
            stack.vexpand = true;

            var empty_page = new Adw.StatusPage ();
            empty_page.icon_name = "x-office-document-symbolic";
            empty_page.title = "Live Preview";
            empty_page.description = "Start typing Typst markup on the left to preview the rendered PDF.";
            stack.add_named (empty_page, "empty");

            var missing_page = new Adw.StatusPage ();
            missing_page.icon_name = "dialog-warning-symbolic";
            missing_page.title = "Typst Compiler Not Found";
            missing_page.description = "Install the “typst” command-line compiler and ensure it is in your PATH to enable live PDF preview.";
            stack.add_named (missing_page, "missing-typst");

            // GNOME Papers PDF View
            pdf_view = new Pps.View ();
            pdf_view.set_model (document_model);
            pdf_view.hexpand = true;
            pdf_view.vexpand = true;

            scrolled = new Gtk.ScrolledWindow ();
            scrolled.hexpand = true;
            scrolled.vexpand = true;
            scrolled.add_css_class ("preview-canvas");
            scrolled.child = pdf_view;

            stack.add_named (scrolled, "preview");
            stack.visible_child_name = TypstCompiler.is_available () ? "empty" : "missing-typst";

            toolbar_view.content = stack;
            append (toolbar_view);

            // Keep UI controls synced with DocumentModel
            document_model.page_changed.connect ((old_page, new_page) => {
                update_page_controls ();
            });
            document_model.notify["scale"].connect (() => {
                update_zoom_controls ();
            });
            document_model.notify["sizing-mode"].connect (() => {
                update_zoom_controls ();
            });
            pdf_view.notify["can-zoom-in"].connect (() => {
                zoom_in_button.sensitive = has_loaded_document && pdf_view.can_zoom_in;
            });
            pdf_view.notify["can-zoom-out"].connect (() => {
                zoom_out_button.sensitive = has_loaded_document && pdf_view.can_zoom_out;
            });
        }

        public void set_compiling (bool compiling) {
            compiling_spinner.visible = compiling;
        }

        public void set_typst_missing () {
            compiling_spinner.visible = false;
            error_banner.revealed = false;
            stack.visible_child_name = "missing-typst";
        }

        public void show_diagnostics (GenericArray<TypstDiagnostic> diagnostics) {
            first_error = null;
            for (int i = 0; i < diagnostics.length; i++) {
                if (diagnostics[i].is_error) {
                    first_error = diagnostics[i];
                    break;
                }
            }
            if (first_error == null && diagnostics.length > 0) {
                first_error = diagnostics[0];
            }

            if (first_error != null) {
                string clean_msg = first_error.message.replace ("\n", " ");
                error_banner.title = "Line %d: %s".printf (first_error.line, clean_msg);
                error_banner.revealed = true;
            } else {
                error_banner.revealed = false;
            }
        }

        public void clear_diagnostics () {
            first_error = null;
            error_banner.revealed = false;
        }

        public void load_pdf (string pdf_path) {
            if (active_load_job != null) {
                active_load_job.cancel ();
                active_load_job = null;
            }

            double saved_v = scrolled.vadjustment.value;
            double saved_h = scrolled.hadjustment.value;
            int saved_page = document_model.get_page ();
            bool had_doc = has_loaded_document;

            var job = new Pps.JobLoad ();
            job.set_uri (File.new_for_path (pdf_path).get_uri ());
            active_load_job = job;

            job.finished.connect (() => {
                if (active_load_job != job) {
                    return;
                }
                active_load_job = null;

                try {
                    if (!job.is_succeeded ()) {
                        return;
                    }
                } catch (Error e) {
                    warning ("Failed to load PDF preview: %s", e.message);
                    return;
                }

                var doc = job.get_loaded_document ();
                if (doc == null) {
                    return;
                }

                document_model.set_document (doc);
                has_loaded_document = true;
                stack.visible_child_name = "preview";

                if (had_doc) {
                    int n_pages = doc.get_n_pages ();
                    if (n_pages > 0 && saved_page >= 0 && saved_page < n_pages) {
                        document_model.set_page (saved_page);
                    }
                    Idle.add (() => {
                        double max_v = double.max (0.0, scrolled.vadjustment.upper - scrolled.vadjustment.page_size);
                        double max_h = double.max (0.0, scrolled.hadjustment.upper - scrolled.hadjustment.page_size);
                        scrolled.vadjustment.value = saved_v.clamp (0.0, max_v);
                        scrolled.hadjustment.value = saved_h.clamp (0.0, max_h);
                        return Source.REMOVE;
                    });
                }

                update_page_controls ();
                update_zoom_controls ();
            });

            job.scheduler_push_job (Pps.JobPriority.PRIORITY_NONE);
        }

        public void zoom_in () {
            if (!has_loaded_document) {
                return;
            }
            document_model.set_sizing_mode (Pps.SizingMode.FREE);
            pdf_view.zoom_in ();
            update_zoom_controls ();
        }

        public void zoom_out () {
            if (!has_loaded_document) {
                return;
            }
            document_model.set_sizing_mode (Pps.SizingMode.FREE);
            pdf_view.zoom_out ();
            update_zoom_controls ();
        }

        public void apply_sizing_mode (string mode_name) {
            switch (mode_name) {
                case "fit-page":
                    document_model.set_sizing_mode (Pps.SizingMode.FIT_PAGE);
                    break;
                case "automatic":
                    document_model.set_sizing_mode (Pps.SizingMode.AUTOMATIC);
                    break;
                default:
                    document_model.set_sizing_mode (Pps.SizingMode.FIT_WIDTH);
                    break;
            }
            update_zoom_controls ();
        }

        public void set_inverted_colors (bool inverted) {
            if (invert_button.active != inverted) {
                invert_button.active = inverted;
            }
            if (document_model.get_inverted_colors () != inverted) {
                document_model.set_inverted_colors (inverted);
            }
        }

        private void update_page_controls () {
            var doc = document_model.get_document ();
            if (doc == null) {
                page_label.label = "—";
                prev_page_button.sensitive = false;
                next_page_button.sensitive = false;
                return;
            }

            int total = doc.get_n_pages ();
            int current = document_model.get_page ();
            if (total <= 0) {
                page_label.label = "—";
                prev_page_button.sensitive = false;
                next_page_button.sensitive = false;
                return;
            }

            page_label.label = "%d / %d".printf (current + 1, total);
            prev_page_button.sensitive = current > 0;
            next_page_button.sensitive = current + 1 < total;
        }

        private void update_zoom_controls () {
            zoom_in_button.sensitive = has_loaded_document && pdf_view.can_zoom_in;
            zoom_out_button.sensitive = has_loaded_document && pdf_view.can_zoom_out;

            switch (document_model.get_sizing_mode ()) {
                case Pps.SizingMode.FIT_WIDTH:
                    zoom_menu_button.label = "Fit Width";
                    break;
                case Pps.SizingMode.FIT_PAGE:
                    zoom_menu_button.label = "Fit Page";
                    break;
                case Pps.SizingMode.AUTOMATIC:
                    zoom_menu_button.label = "Auto";
                    break;
                case Pps.SizingMode.FREE:
                    int pct = (int) Math.round (document_model.get_scale () * 100.0);
                    zoom_menu_button.label = "%d%%".printf (pct);
                    break;
            }
        }
    }
}
