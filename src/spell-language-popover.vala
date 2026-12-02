namespace Galley {

    public class SpellLanguagePopover : Gtk.Popover {
        private MultiSpellChecker spell_checker;
        private GLib.Settings settings;

        private Gtk.Switch enabled_switch;
        private Gtk.SearchEntry? filter_entry = null;
        private Gtk.Stack? stack = null;
        private Gtk.ListBox? list_box = null;

        private class RowBinding : Object {
            public string code;
            public Gtk.CheckButton check;

            public RowBinding (string code, Gtk.CheckButton check) {
                this.code = code;
                this.check = check;
            }
        }

        private GenericArray<RowBinding> row_bindings = new GenericArray<RowBinding> ();

        public SpellLanguagePopover (MultiSpellChecker spell_checker, GLib.Settings settings) {
            this.spell_checker = spell_checker;
            this.settings = settings;

            build_ui ();

            spell_checker.changed.connect (sync_checks);

            show.connect (() => {
                if (filter_entry != null) {
                    filter_entry.text = "";
                    populate_rows ();
                    filter_entry.grab_focus ();
                } else {
                    sync_checks ();
                }
            });
        }

        private void build_ui () {
            width_request = 300;
            add_css_class ("spell-language-popover");

            var root_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            root_box.margin_top = 6;
            root_box.margin_bottom = 6;
            root_box.margin_start = 6;
            root_box.margin_end = 6;

            // Header toggle: Check Spelling
            var toggle_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            toggle_box.margin_top = 2;
            toggle_box.margin_bottom = 2;
            toggle_box.margin_start = 6;
            toggle_box.margin_end = 6;

            var toggle_label = new Gtk.Label ("Check Spelling");
            toggle_label.hexpand = true;
            toggle_label.xalign = 0.0f;
            toggle_box.append (toggle_label);

            enabled_switch = new Gtk.Switch ();
            enabled_switch.valign = Gtk.Align.CENTER;
            settings.bind ("spell-check", enabled_switch, "active", SettingsBindFlags.DEFAULT);
            toggle_box.append (enabled_switch);

            root_box.append (toggle_box);
            root_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

            if (!spell_checker.has_installed_dictionaries ()) {
                var empty_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
                empty_box.margin_top = 18;
                empty_box.margin_bottom = 18;
                empty_box.margin_start = 12;
                empty_box.margin_end = 12;

                var icon = new Gtk.Image.from_icon_name ("tools-check-spelling-symbolic");
                icon.pixel_size = 28;
                icon.add_css_class ("dim-label");
                empty_box.append (icon);

                var title = new Gtk.Label ("No Dictionaries Installed");
                title.add_css_class ("heading");
                title.add_css_class ("dim-label");
                empty_box.append (title);

                var desc = new Gtk.Label (
                    "Install Hunspell or Nuspell language packs (e.g. English and German) to check spelling."
                );
                desc.wrap = true;
                desc.max_width_chars = 30;
                desc.justify = Gtk.Justification.CENTER;
                desc.add_css_class ("caption");
                desc.add_css_class ("dim-label");
                empty_box.append (desc);

                root_box.append (empty_box);
                child = root_box;
                return;
            }

            var hint_label = new Gtk.Label ("Select one or more languages:");
            hint_label.xalign = 0.0f;
            hint_label.margin_start = 6;
            hint_label.add_css_class ("caption");
            hint_label.add_css_class ("dim-label");
            root_box.append (hint_label);

            filter_entry = new Gtk.SearchEntry ();
            filter_entry.placeholder_text = "Filter languages…";
            filter_entry.hexpand = true;
            filter_entry.search_changed.connect (populate_rows);
            filter_entry.stop_search.connect (() => popdown ());
            filter_entry.activate.connect (() => {
                if (list_box != null) {
                    var first = list_box.get_row_at_index (0);
                    if (first != null) {
                        first.activate ();
                    }
                }
            });
            root_box.append (filter_entry);

            stack = new Gtk.Stack ();
            stack.vhomogeneous = false;
            stack.hexpand = true;

            var scrolled = new Gtk.ScrolledWindow ();
            scrolled.hscrollbar_policy = Gtk.PolicyType.NEVER;
            scrolled.vscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
            scrolled.propagate_natural_height = true;
            scrolled.max_content_height = 250;

            list_box = new Gtk.ListBox ();
            list_box.selection_mode = Gtk.SelectionMode.NONE;
            list_box.activate_on_single_click = true;
            list_box.add_css_class ("recent-files-list");
            list_box.row_activated.connect ((row) => {
                string? code = row.get_data<string> ("lang-code");
                if (code != null && code.length > 0) {
                    spell_checker.toggle_language (code);
                }
            });
            scrolled.child = list_box;
            stack.add_named (scrolled, "list");

            var no_match_label = new Gtk.Label ("No Matching Languages");
            no_match_label.margin_top = 18;
            no_match_label.margin_bottom = 18;
            no_match_label.add_css_class ("dim-label");
            stack.add_named (no_match_label, "empty");

            root_box.append (stack);
            child = root_box;

            populate_rows ();
        }

        private void populate_rows () {
            if (list_box == null || stack == null) {
                return;
            }

            row_bindings.remove_range (0, row_bindings.length);
            Gtk.Widget? child_row = list_box.get_first_child ();
            while (child_row != null) {
                var next = child_row.get_next_sibling ();
                list_box.remove (child_row);
                child_row = next;
            }

            string query = (filter_entry != null) ? filter_entry.text.strip ().casefold () : "";
            var langs = spell_checker.get_available_languages ();
            int matched = 0;

            for (int i = 0; i < langs.length; i++) {
                var info = langs[i];
                if (query.length > 0) {
                    bool hit = info.name.casefold ().contains (query) ||
                               info.code.casefold ().contains (query);
                    if (!hit) {
                        continue;
                    }
                }

                var row = new Gtk.ListBoxRow ();
                row.activatable = true;
                row.set_data_full ("lang-code", info.code.dup (), free);

                var hbox = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
                hbox.margin_top = 6;
                hbox.margin_bottom = 6;
                hbox.margin_start = 6;
                hbox.margin_end = 8;

                var check = new Gtk.CheckButton ();
                check.active = spell_checker.enabled && spell_checker.is_language_active (info.code);
                check.can_target = false;
                check.focusable = false;
                check.valign = Gtk.Align.CENTER;
                hbox.append (check);

                var name_label = new Gtk.Label (info.name);
                name_label.hexpand = true;
                name_label.xalign = 0.0f;
                name_label.ellipsize = Pango.EllipsizeMode.END;
                hbox.append (name_label);

                var code_label = new Gtk.Label (info.code);
                code_label.add_css_class ("caption");
                code_label.add_css_class ("dim-label");
                hbox.append (code_label);

                row.child = hbox;
                list_box.append (row);
                row_bindings.add (new RowBinding (info.code, check));
                matched++;
            }

            stack.visible_child_name = (matched > 0) ? "list" : "empty";
        }

        private void sync_checks () {
            for (int i = 0; i < row_bindings.length; i++) {
                var b = row_bindings[i];
                b.check.active = spell_checker.enabled && spell_checker.is_language_active (b.code);
            }
        }
    }
}
