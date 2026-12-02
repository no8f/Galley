namespace Galley {

    [CCode (cname = "gtk_widget_class_set_css_name", cheader_filename = "gtk/gtk.h")]
    private extern void widget_class_set_css_name (void* widget_class, string name);

    [CCode (has_target = false)]
    private delegate GLib.Type GetTypeFunc ();

    public class Application : Adw.Application {
        private GLib.Settings settings;
        private TypeClass? assistant_class_ref = null;

        public Application () {
            Object (
                application_id: Config.APP_ID,
                flags: ApplicationFlags.HANDLES_OPEN
            );
        }

        protected override void startup () {
            base.startup ();

            override_assistant_css_name ();
            register_gtksource_resources ();
            settings = load_settings ();
            load_css ();
            setup_color_scheme ();
            setup_actions ();
            setup_accelerators ();
        }

        protected override void activate () {
            var win = active_window;
            if (win == null) {
                win = new Window (this, settings, null);
            }
            win.present ();
        }

        protected override void open (File[] files, string hint) {
            foreach (unowned File file in files) {
                var win = new Window (this, settings, file);
                win.present ();
            }
        }

        private void override_assistant_css_name () {
            // Reset GtkSourceAssistant's CSS element name back to "popover" before
            // any completion popup is created so GtkSourceCompletionList and
            // GtkSourceCompletionInfo natively inherit both Libadwaita's popover
            // theme and any user overrides in ~/.config/gtk-4.0/gtk.css.
            GtkSource.init ();

            var self_module = GLib.Module.open (null, GLib.ModuleFlags.LAZY);
            if (self_module == null) {
                return;
            }

            void* sym = null;
            if (!self_module.symbol ("_gtk_source_assistant_get_type", out sym) || sym == null) {
                return;
            }

            var get_type_fn = (GetTypeFunc) sym;
            var assistant_type = get_type_fn ();
            if (assistant_type == Type.INVALID || !assistant_type.is_a (typeof (Gtk.Popover))) {
                return;
            }

            assistant_class_ref = assistant_type.class_ref ();
            if (assistant_class_ref != null) {
                widget_class_set_css_name (assistant_class_ref, "popover");
            }
        }

        private void register_gtksource_resources () {
            // Register bundled Typst language spec and snippets directly from GResource
            var lang_manager = GtkSource.LanguageManager.get_default ();
            string lang_res = "resource://%s/language-specs/".printf (Config.RESOURCE_PATH);
            append_search_path_lang (lang_manager, lang_res);

            var snippet_manager = GtkSource.SnippetManager.get_default ();
            string snippet_res = "resource://%s/snippets/".printf (Config.RESOURCE_PATH);
            append_search_path_snippet (snippet_manager, snippet_res);
        }

        private void append_search_path_lang (GtkSource.LanguageManager manager, string dir) {
            unowned string[] existing = manager.get_search_path ();
            var paths = new GenericArray<string> ();
            paths.add (dir);
            foreach (unowned string p in existing) {
                if (p != dir) {
                    paths.add (p);
                }
            }
            string[] arr = new string[paths.length];
            for (int i = 0; i < paths.length; i++) {
                arr[i] = paths[i];
            }
            manager.set_search_path (arr);
        }

        private void append_search_path_snippet (GtkSource.SnippetManager manager, string dir) {
            unowned string[] existing = manager.get_search_path ();
            var paths = new GenericArray<string> ();
            paths.add (dir);
            foreach (unowned string p in existing) {
                if (p != dir) {
                    paths.add (p);
                }
            }
            string[] arr = new string[paths.length];
            for (int i = 0; i < paths.length; i++) {
                arr[i] = paths[i];
            }
            manager.set_search_path (arr);
        }

        private GLib.Settings load_settings () {
            var default_source = SettingsSchemaSource.get_default ();
            if (default_source != null && default_source.lookup (Config.APP_ID, true) != null) {
                return new GLib.Settings (Config.APP_ID);
            }

            // Fallback to build directory schema when running uninstalled
            try {
                var build_source = new SettingsSchemaSource.from_directory (
                    Config.BUILDDIR_DATA,
                    default_source,
                    false
                );
                var schema = build_source.lookup (Config.APP_ID, true);
                if (schema != null) {
                    return new GLib.Settings.full (schema, null, null);
                }
            } catch (Error e) {
                warning ("Could not load local GSettings schema from %s: %s", Config.BUILDDIR_DATA, e.message);
            }

            return new GLib.Settings (Config.APP_ID);
        }

        private void load_css () {
            var display = Gdk.Display.get_default ();
            if (display == null) {
                return;
            }
            var provider = new Gtk.CssProvider ();
            provider.load_from_resource ("%s/style.css".printf (Config.RESOURCE_PATH));
            Gtk.StyleContext.add_provider_for_display (
                display,
                provider,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
            );
        }

        private void setup_color_scheme () {
            apply_color_scheme ();
            settings.changed["color-scheme"].connect (apply_color_scheme);
        }

        private void apply_color_scheme () {
            var style_manager = Adw.StyleManager.get_default ();
            switch (settings.get_string ("color-scheme")) {
                case "light":
                    style_manager.color_scheme = Adw.ColorScheme.FORCE_LIGHT;
                    break;
                case "dark":
                    style_manager.color_scheme = Adw.ColorScheme.FORCE_DARK;
                    break;
                default:
                    style_manager.color_scheme = Adw.ColorScheme.DEFAULT;
                    break;
            }
        }

        private void setup_actions () {
            var entries = new ActionEntry[] {
                { "preferences", on_preferences },
                { "shortcuts", on_shortcuts },
                { "about", on_about },
                { "quit", on_quit }
            };
            add_action_entries (entries, this);
        }

        private void setup_accelerators () {
            set_accels_for_action ("win.new", { "<Control>n" });
            set_accels_for_action ("win.open", { "<Control>o" });
            set_accels_for_action ("win.open-recent", { "<Control>k" });
            set_accels_for_action ("win.save", { "<Control>s" });
            set_accels_for_action ("win.save-as", { "<Control><Shift>s" });
            set_accels_for_action ("win.export-pdf", { "<Control>e" });
            set_accels_for_action ("win.resources", { "<Control><Shift>r" });
            set_accels_for_action ("win.find", { "<Control>f" });
            set_accels_for_action ("win.replace", { "<Control>h" });
            set_accels_for_action ("win.toggle-docs", { "F1", "<Control><Shift>d" });
            set_accels_for_action ("win.toggle-preview", { "F9", "<Control>p" });
            set_accels_for_action ("win.zoom-in", { "<Control>plus", "<Control>equal", "<Control>KP_Add" });
            set_accels_for_action ("win.zoom-out", { "<Control>minus", "<Control>KP_Subtract" });
            set_accels_for_action ("win.zoom-fit-width", { "<Control>0", "<Control>KP_0" });
            set_accels_for_action ("win.close-window", { "<Control>w" });

            set_accels_for_action ("app.preferences", { "<Control>comma" });
            set_accels_for_action ("app.shortcuts", { "<Control>question" });
            set_accels_for_action ("app.quit", { "<Control>q" });
        }

        private void on_preferences () {
            var dialog = new PreferencesDialog (settings);
            dialog.present (active_window);
        }

        private void on_shortcuts () {
            var builder = new Gtk.Builder.from_resource (
                "%s/ui/shortcuts-dialog.ui".printf (Config.RESOURCE_PATH)
            );
            var dialog = builder.get_object ("shortcuts_dialog") as Adw.ShortcutsDialog;
            if (dialog != null) {
                dialog.present (active_window);
            }
        }

        private void on_about () {
            var dialog = new Adw.AboutDialog ();
            dialog.application_name = "Galley";
            dialog.application_icon = Config.APP_ID;
            dialog.version = Config.VERSION;
            dialog.comments = "A native GNOME split-view editor for Typst documents with live PDF preview.";
            dialog.license_type = Gtk.License.GPL_3_0;
            dialog.developers = { "Galley Contributors" };
            dialog.add_acknowledgement_section (
                "Built With",
                {
                    "GTK 4 & Libadwaita",
                    "GtkSourceView 5",
                    "libspelling",
                    "WebKitGTK 6",
                    "GNOME Papers (libppsview)",
                    "Typst"
                }
            );
            dialog.present (active_window);
        }

        private void on_quit () {
            var windows = get_windows ().copy ();
            if (windows.length () > 0) {
                foreach (unowned Gtk.Window win in windows) {
                    var adw_win = win as Adw.ApplicationWindow;
                    if (adw_win != null) {
                        while (adw_win.visible_dialog != null) {
                            adw_win.visible_dialog.force_close ();
                        }
                    }
                    win.close ();
                }
            } else {
                quit ();
            }
        }
    }
}
