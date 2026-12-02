namespace Galley {

    public class RecentFilesPopover : Gtk.Popover {
        private const int MAX_RECENT_FILES = 25;

        private GLib.Settings settings;
        private Gtk.SearchEntry filter_entry;
        private Gtk.Stack stack;
        private Gtk.ListBox list_box;
        private Gtk.Button clear_button;
        private ulong recent_changed_id = 0;

        private struct Entry {
            public string uri;
            public string title;
            public string subtitle;
            public int64 sort_time;
        }

        private GenericArray<Entry?> all_entries = new GenericArray<Entry?> ();

        public signal void file_selected (File file);

        public RecentFilesPopover (GLib.Settings settings) {
            this.settings = settings;
            build_ui ();

            var manager = Gtk.RecentManager.get_default ();
            recent_changed_id = manager.changed.connect (() => {
                if (visible) {
                    reload_entries ();
                }
            });

            settings.changed["recent-files"].connect (() => {
                if (visible) {
                    reload_entries ();
                }
            });

            show.connect (() => {
                filter_entry.text = "";
                reload_entries ();
                filter_entry.grab_focus ();
            });
        }

        public override void dispose () {
            if (recent_changed_id != 0) {
                Gtk.RecentManager.get_default ().disconnect (recent_changed_id);
                recent_changed_id = 0;
            }
            base.dispose ();
        }

        public void record_file (File file) {
            string uri = file.get_uri ();
            if (uri.length == 0) {
                return;
            }

            // Register in freedesktop/GNOME RecentManager
            Gtk.RecentData data = Gtk.RecentData ();
            data.display_name = file.get_basename ();
            data.mime_type = "text/x-typst";
            data.app_name = Config.APP_ID;
            data.app_exec = "galley %u";
            Gtk.RecentManager.get_default ().add_full (uri, data);

            // Also prepend in app GSettings MRU list so ordering is reliable across sandboxes
            string[] existing = settings.get_strv ("recent-files");
            var updated = new GenericArray<string> ();
            updated.add (uri);
            foreach (unowned string item in existing) {
                if (item != uri && item.length > 0 && updated.length < MAX_RECENT_FILES) {
                    updated.add (item);
                }
            }

            string[] arr = new string[updated.length];
            for (int i = 0; i < updated.length; i++) {
                arr[i] = updated[i];
            }
            settings.set_strv ("recent-files", arr);
        }

        public void remove_file_uri (string uri) {
            string[] existing = settings.get_strv ("recent-files");
            var updated = new GenericArray<string> ();
            foreach (unowned string item in existing) {
                if (item != uri && item.length > 0) {
                    updated.add (item);
                }
            }
            string[] arr = new string[updated.length];
            for (int i = 0; i < updated.length; i++) {
                arr[i] = updated[i];
            }
            settings.set_strv ("recent-files", arr);

            try {
                if (Gtk.RecentManager.get_default ().has_item (uri)) {
                    Gtk.RecentManager.get_default ().remove_item (uri);
                }
            } catch (Error e) {
                // Ignore if already absent
            }

            reload_entries ();
        }

        private void clear_recent_files () {
            string[] existing = settings.get_strv ("recent-files");
            var manager = Gtk.RecentManager.get_default ();
            foreach (unowned string uri in existing) {
                try {
                    if (manager.has_item (uri)) {
                        manager.remove_item (uri);
                    }
                } catch (Error e) {}
            }
            settings.set_strv ("recent-files", {});
            reload_entries ();
        }

        private void build_ui () {
            width_request = 340;
            add_css_class ("recent-files-popover");

            var root_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            root_box.margin_top = 4;
            root_box.margin_bottom = 4;
            root_box.margin_start = 4;
            root_box.margin_end = 4;

            filter_entry = new Gtk.SearchEntry ();
            filter_entry.placeholder_text = "Search recent documents…";
            filter_entry.hexpand = true;
            filter_entry.search_changed.connect (populate_filtered_rows);
            filter_entry.activate.connect (() => {
                var first = list_box.get_row_at_index (0);
                if (first != null) {
                    first.activate ();
                }
            });
            filter_entry.stop_search.connect (() => popdown ());
            root_box.append (filter_entry);

            stack = new Gtk.Stack ();
            stack.vhomogeneous = false;
            stack.hexpand = true;

            var scrolled = new Gtk.ScrolledWindow ();
            scrolled.hscrollbar_policy = Gtk.PolicyType.NEVER;
            scrolled.vscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
            scrolled.propagate_natural_height = true;
            scrolled.max_content_height = 320;

            list_box = new Gtk.ListBox ();
            list_box.selection_mode = Gtk.SelectionMode.NONE;
            list_box.activate_on_single_click = true;
            list_box.add_css_class ("recent-files-list");
            list_box.row_activated.connect ((row) => {
                string? uri = row.get_data<string> ("recent-uri");
                if (uri != null && uri.length > 0) {
                    popdown ();
                    file_selected (File.new_for_uri (uri));
                }
            });
            scrolled.child = list_box;
            stack.add_named (scrolled, "list");

            var empty_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            empty_box.margin_top = 24;
            empty_box.margin_bottom = 24;
            empty_box.margin_start = 12;
            empty_box.margin_end = 12;
            empty_box.valign = Gtk.Align.CENTER;

            var empty_icon = new Gtk.Image.from_icon_name ("document-open-recent-symbolic");
            empty_icon.pixel_size = 32;
            empty_icon.add_css_class ("dim-label");
            empty_box.append (empty_icon);

            var empty_label = new Gtk.Label ("No Recent Documents");
            empty_label.add_css_class ("heading");
            empty_label.add_css_class ("dim-label");
            empty_box.append (empty_label);

            stack.add_named (empty_box, "empty");
            root_box.append (stack);

            var footer_sep = new Gtk.Separator (Gtk.Orientation.HORIZONTAL);
            root_box.append (footer_sep);

            var footer_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);

            var open_other_button = new Gtk.Button.with_mnemonic ("_Open Other Document…");
            open_other_button.hexpand = true;
            open_other_button.add_css_class ("flat");
            open_other_button.clicked.connect (() => {
                popdown ();
                activate_action ("win.open", null);
            });
            footer_box.append (open_other_button);

            clear_button = new Gtk.Button.from_icon_name ("user-trash-symbolic");
            clear_button.tooltip_text = "Clear Recent Documents";
            clear_button.add_css_class ("flat");
            clear_button.clicked.connect (clear_recent_files);
            footer_box.append (clear_button);

            root_box.append (footer_box);
            child = root_box;
        }

        private void reload_entries () {
            all_entries.remove_range (0, all_entries.length);
            var seen = new GenericSet<string> (str_hash, str_equal);

            // 1. App MRU list from GSettings (preserves exact recent edit order)
            string[] stored = settings.get_strv ("recent-files");
            int64 rank = 1000000000000LL;
            foreach (unowned string uri in stored) {
                if (uri.length == 0 || seen.contains (uri)) {
                    continue;
                }
                var file = File.new_for_uri (uri);
                if (file.is_native () && !file.query_exists ()) {
                    continue;
                }
                seen.add (uri);
                all_entries.add (make_entry_for_file (file, uri, rank--));
            }

            // 2. System Gtk.RecentManager `.typ` files opened in other sessions/apps
            var recent_items = Gtk.RecentManager.get_default ().get_items ();
            var system_entries = new GenericArray<Entry?> ();
            foreach (unowned Gtk.RecentInfo info in recent_items) {
                unowned string uri = info.get_uri ();
                if (uri == null || uri.length == 0 || seen.contains (uri)) {
                    continue;
                }
                bool is_typst = uri.down ().has_suffix (".typ") ||
                                info.get_mime_type () == "text/x-typst" ||
                                info.has_application (Config.APP_ID);
                if (!is_typst) {
                    continue;
                }
                if (info.is_local () && !info.exists ()) {
                    continue;
                }
                seen.add (uri);
                var file = File.new_for_uri (uri);
                unowned GLib.DateTime? visited = info.get_visited ();
                int64 ts = (visited != null) ? visited.to_unix () : 0;
                system_entries.add (make_entry_for_file (file, uri, ts));
            }

            system_entries.sort ((a, b) => {
                if (a.sort_time > b.sort_time) return -1;
                if (a.sort_time < b.sort_time) return 1;
                return 0;
            });

            for (int i = 0; i < system_entries.length && all_entries.length < MAX_RECENT_FILES; i++) {
                all_entries.add (system_entries[i]);
            }

            clear_button.sensitive = all_entries.length > 0;
            populate_filtered_rows ();
        }

        private Entry make_entry_for_file (File file, string uri, int64 sort_time) {
            string title = file.get_basename () ?? uri;
            string subtitle = "";
            var parent = file.get_parent ();
            if (parent != null) {
                string? parent_path = parent.get_path ();
                if (parent_path != null) {
                    string home = Environment.get_home_dir ();
                    if (home.length > 0 && parent_path.has_prefix (home)) {
                        subtitle = "~" + parent_path.substring (home.length);
                    } else {
                        subtitle = parent_path;
                    }
                } else {
                    subtitle = parent.get_uri ();
                }
            }

            Entry entry = {
                uri: uri,
                title: title,
                subtitle: subtitle,
                sort_time: sort_time
            };
            return entry;
        }

        private void populate_filtered_rows () {
            Gtk.Widget? child_row = list_box.get_first_child ();
            while (child_row != null) {
                var next = child_row.get_next_sibling ();
                list_box.remove (child_row);
                child_row = next;
            }

            string query = filter_entry.text.strip ().casefold ();
            int matched = 0;

            for (int i = 0; i < all_entries.length; i++) {
                Entry? e = all_entries[i];
                if (e == null) {
                    continue;
                }

                if (query.length > 0) {
                    bool hit = e.title.casefold ().contains (query) ||
                               e.subtitle.casefold ().contains (query);
                    if (!hit) {
                        continue;
                    }
                }

                list_box.append (create_row (e));
                matched++;
            }

            stack.visible_child_name = (matched > 0) ? "list" : "empty";
        }

        private Gtk.ListBoxRow create_row (Entry e) {
            var row = new Gtk.ListBoxRow ();
            row.activatable = true;
            row.set_data_full ("recent-uri", e.uri.dup (), free);

            var hbox = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            hbox.margin_top = 6;
            hbox.margin_bottom = 6;
            hbox.margin_start = 8;
            hbox.margin_end = 4;

            var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            labels_box.hexpand = true;

            var title_label = new Gtk.Label (e.title);
            title_label.xalign = 0.0f;
            title_label.ellipsize = Pango.EllipsizeMode.END;
            labels_box.append (title_label);

            if (e.subtitle.length > 0) {
                var sub_label = new Gtk.Label (e.subtitle);
                sub_label.xalign = 0.0f;
                sub_label.ellipsize = Pango.EllipsizeMode.MIDDLE;
                sub_label.add_css_class ("caption");
                sub_label.add_css_class ("dim-label");
                labels_box.append (sub_label);
            }

            hbox.append (labels_box);

            string uri_copy = e.uri;
            var remove_btn = new Gtk.Button.from_icon_name ("window-close-symbolic");
            remove_btn.valign = Gtk.Align.CENTER;
            remove_btn.tooltip_text = "Remove from Recent";
            remove_btn.add_css_class ("flat");
            remove_btn.add_css_class ("circular");
            remove_btn.clicked.connect (() => {
                remove_file_uri (uri_copy);
            });
            hbox.append (remove_btn);

            row.child = hbox;
            return row;
        }
    }
}
