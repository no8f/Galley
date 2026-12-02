namespace Galley {

    [GtkTemplate (ui = "/io/github/galley/Galley/ui/preferences-dialog.ui")]
    public class PreferencesDialog : Adw.PreferencesDialog {
        [GtkChild] private unowned Adw.ComboRow color_scheme_row;
        [GtkChild] private unowned Adw.ComboRow style_scheme_row;
        [GtkChild] private unowned Adw.SwitchRow use_system_font_row;
        [GtkChild] private unowned Adw.ActionRow custom_font_row;
        [GtkChild] private unowned Gtk.FontDialogButton custom_font_button;
        [GtkChild] private unowned Adw.SwitchRow show_line_numbers_row;
        [GtkChild] private unowned Adw.SwitchRow highlight_current_line_row;
        [GtkChild] private unowned Adw.SwitchRow wrap_text_row;
        [GtkChild] private unowned Adw.SpinRow tab_width_row;
        [GtkChild] private unowned Adw.SwitchRow insert_spaces_row;
        [GtkChild] private unowned Adw.SwitchRow auto_completion_row;
        [GtkChild] private unowned Adw.SwitchRow spell_check_row;
        [GtkChild] private unowned Adw.ExpanderRow spell_languages_row;
        [GtkChild] private unowned Adw.SwitchRow invert_preview_row;

        private class LangCheckBinding : Object {
            public string code;
            public Gtk.CheckButton check;

            public LangCheckBinding (string code, Gtk.CheckButton check) {
                this.code = code;
                this.check = check;
            }
        }

        private GLib.Settings settings;
        private GenericArray<string> scheme_ids = new GenericArray<string> ();
        private GenericArray<LangCheckBinding> lang_checks = new GenericArray<LangCheckBinding> ();
        private bool updating_ui = false;

        public PreferencesDialog (GLib.Settings settings) {
            this.settings = settings;
            setup_bindings ();
        }

        private void setup_bindings () {
            updating_ui = true;

            // Color scheme
            string color_scheme = settings.get_string ("color-scheme");
            if (color_scheme == "light") {
                color_scheme_row.selected = 1;
            } else if (color_scheme == "dark") {
                color_scheme_row.selected = 2;
            } else {
                color_scheme_row.selected = 0;
            }
            color_scheme_row.notify["selected"].connect (() => {
                if (updating_ui) {
                    return;
                }
                switch (color_scheme_row.selected) {
                    case 1:
                        settings.set_string ("color-scheme", "light");
                        break;
                    case 2:
                        settings.set_string ("color-scheme", "dark");
                        break;
                    default:
                        settings.set_string ("color-scheme", "default");
                        break;
                }
            });

            // Syntax style scheme
            populate_style_schemes ();

            // Font
            settings.bind ("use-system-font", use_system_font_row, "active", SettingsBindFlags.DEFAULT);
            settings.bind (
                "use-system-font",
                custom_font_row,
                "sensitive",
                SettingsBindFlags.GET | SettingsBindFlags.INVERT_BOOLEAN
            );

            var font_desc = Pango.FontDescription.from_string (settings.get_string ("custom-font"));
            custom_font_button.font_desc = font_desc;
            custom_font_button.notify["font-desc"].connect (() => {
                if (updating_ui || custom_font_button.font_desc == null) {
                    return;
                }
                settings.set_string ("custom-font", custom_font_button.font_desc.to_string ());
            });

            // Editing toggles
            settings.bind ("show-line-numbers", show_line_numbers_row, "active", SettingsBindFlags.DEFAULT);
            settings.bind ("highlight-current-line", highlight_current_line_row, "active", SettingsBindFlags.DEFAULT);
            settings.bind ("wrap-text", wrap_text_row, "active", SettingsBindFlags.DEFAULT);
            settings.bind ("insert-spaces", insert_spaces_row, "active", SettingsBindFlags.DEFAULT);
            settings.bind ("auto-completion", auto_completion_row, "active", SettingsBindFlags.DEFAULT);
            settings.bind ("spell-check", spell_check_row, "active", SettingsBindFlags.DEFAULT);
            settings.bind ("invert-preview-colors", invert_preview_row, "active", SettingsBindFlags.DEFAULT);

            tab_width_row.value = (double) settings.get_uint ("tab-width");
            tab_width_row.notify["value"].connect (() => {
                if (!updating_ui) {
                    settings.set_uint ("tab-width", (uint) tab_width_row.value);
                }
            });

            // Multi-language spell checking
            populate_spell_languages ();
            settings.changed["spell-check-languages"].connect (sync_spell_language_checks);
            settings.changed["spell-check"].connect (sync_spell_language_checks);

            updating_ui = false;
        }

        private void populate_style_schemes () {
            var list = new Gtk.StringList (null);
            scheme_ids.remove_range (0, scheme_ids.length);

            list.append ("Follow System (Adwaita)");
            scheme_ids.add ("");

            var manager = GtkSource.StyleSchemeManager.get_default ();
            string current = settings.get_string ("style-scheme");
            uint selected_idx = 0;

            unowned string[]? ids = manager.get_scheme_ids ();
            if (ids != null) {
                foreach (unowned string id in ids) {
                    var scheme = manager.get_scheme (id);
                    string display_name = (scheme != null) ? scheme.get_name () : id;
                    scheme_ids.add (id);
                    list.append (display_name);
                    if (id == current) {
                        selected_idx = (uint) (scheme_ids.length - 1);
                    }
                }
            }

            style_scheme_row.model = list;
            style_scheme_row.selected = selected_idx;

            style_scheme_row.notify["selected"].connect (() => {
                if (updating_ui) {
                    return;
                }
                uint idx = style_scheme_row.selected;
                if (idx < scheme_ids.length) {
                    settings.set_string ("style-scheme", scheme_ids[(int) idx]);
                }
            });
        }

        private void populate_spell_languages () {
            var provider = Spelling.Provider.get_default ();
            var langs = provider.list_languages ();
            uint n = langs.get_n_items ();

            lang_checks.remove_range (0, lang_checks.length);

            if (n == 0) {
                spell_languages_row.sensitive = false;
                spell_languages_row.subtitle = "Install Enchant / Hunspell language packs to enable dictionaries";
                return;
            }

            var items = new GenericArray<SpellLanguageInfo> ();
            for (uint i = 0; i < n; i++) {
                var lang = langs.get_item (i) as Spelling.Language;
                if (lang == null) {
                    continue;
                }
                string code = lang.get_code () ?? "";
                if (code.length == 0) {
                    continue;
                }
                string name = lang.get_name () ?? code;
                items.add (new SpellLanguageInfo (code, name, lang.get_group () ?? ""));
            }

            items.sort ((a, b) => a.name.collate (b.name));

            for (int i = 0; i < items.length; i++) {
                var info = items[i];
                string code_copy = info.code;

                var row = new Adw.ActionRow ();
                row.title = info.name;
                row.subtitle = info.code;
                row.activatable = true;

                var check = new Gtk.CheckButton ();
                check.valign = Gtk.Align.CENTER;
                check.can_target = false;
                check.focusable = false;
                row.add_prefix (check);

                row.activated.connect (() => {
                    toggle_pref_language (code_copy);
                });

                spell_languages_row.add_row (row);
                lang_checks.add (new LangCheckBinding (code_copy, check));
            }

            settings.bind ("spell-check", spell_languages_row, "sensitive", SettingsBindFlags.GET);
            sync_spell_language_checks ();
        }

        private GenericArray<string> get_resolved_codes () {
            var res = new GenericArray<string> ();
            var provider = Spelling.Provider.get_default ();

            string[] configured = settings.get_strv ("spell-check-languages");
            if (configured.length == 0) {
                string legacy = settings.get_string ("spell-check-language");
                if (legacy.length > 0) {
                    configured = { legacy };
                } else {
                    string? def_code = provider.get_default_code ();
                    if (def_code != null && def_code.length > 0 && provider.supports_language (def_code)) {
                        configured = { def_code };
                    } else if (lang_checks.length > 0) {
                        configured = { lang_checks[0].code };
                    }
                }
            }

            foreach (unowned string c in configured) {
                if (c.length > 0 && provider.supports_language (c)) {
                    res.add (c);
                }
            }
            return res;
        }

        private void toggle_pref_language (string code) {
            var current = get_resolved_codes ();
            var updated = new GenericArray<string> ();
            bool was_present = false;

            for (int i = 0; i < current.length; i++) {
                if (current[i] == code) {
                    was_present = true;
                } else {
                    updated.add (current[i]);
                }
            }

            if (!was_present) {
                updated.add (code);
            }

            string[] arr = new string[updated.length];
            for (int i = 0; i < updated.length; i++) {
                arr[i] = updated[i];
            }

            settings.set_strv ("spell-check-languages", arr);
            if (arr.length == 0) {
                settings.set_boolean ("spell-check", false);
            } else if (!settings.get_boolean ("spell-check")) {
                settings.set_boolean ("spell-check", true);
            }
        }

        private void sync_spell_language_checks () {
            if (lang_checks.length == 0) {
                return;
            }

            bool enabled = settings.get_boolean ("spell-check");
            var active = get_resolved_codes ();
            var active_set = new GenericSet<string> (str_hash, str_equal);
            for (int i = 0; i < active.length; i++) {
                active_set.add (active[i]);
            }

            var summary = new StringBuilder ();
            for (int i = 0; i < lang_checks.length; i++) {
                var b = lang_checks[i];
                bool is_on = enabled && active_set.contains (b.code);
                b.check.active = is_on;
                if (is_on) {
                    if (summary.len > 0) {
                        summary.append (", ");
                    }
                    summary.append (b.code);
                }
            }

            spell_languages_row.subtitle = (summary.len > 0)
                ? summary.str
                : "Select one or more dictionaries to check simultaneously";
        }
    }
}
