namespace Galley {

    public class ResourcesPopover : Gtk.Popover {
        private ResourceManager resource_manager;
        private GtkSource.Buffer buffer;

        private Adw.ViewStack view_stack;
        private Adw.ViewStackPage images_page;
        private Adw.ViewStackPage citations_page;

        private Gtk.SearchEntry image_filter_entry;
        private Gtk.Stack images_stack;
        private Gtk.ListBox images_list_box;
        private Gtk.Label images_empty_title;

        private Gtk.Box bib_sources_section;
        private Gtk.ListBox bib_list_box;
        private Gtk.SearchEntry citation_filter_entry;
        private Gtk.Stack citations_stack;
        private Gtk.ListBox citations_list_box;
        private Gtk.Label citations_empty_title;
        private Gtk.Label citations_empty_subtitle;

        private HashTable<string, Gdk.Texture> thumb_cache;

        public signal void insert_figure (string rel_path);
        public signal void insert_image (string rel_path);
        public signal void insert_bibliography (string rel_path);
        public signal void insert_citation (CitationEntry entry);
        public signal void toast_requested (string message);

        public ResourcesPopover (ResourceManager resource_manager, GtkSource.Buffer buffer) {
            this.resource_manager = resource_manager;
            this.buffer = buffer;
            this.thumb_cache = new HashTable<string, Gdk.Texture> (str_hash, str_equal);

            build_ui ();

            resource_manager.changed.connect (() => {
                update_badges ();
                if (visible) {
                    reload_all ();
                }
            });

            show.connect (() => {
                resource_manager.refresh ();
                reload_all ();
                focus_active_search ();
            });

            view_stack.notify["visible-child-name"].connect (() => {
                if (visible) {
                    focus_active_search ();
                }
            });

            update_badges ();
        }

        private void focus_active_search () {
            if (view_stack.visible_child_name == "citations") {
                citation_filter_entry.grab_focus ();
            } else {
                image_filter_entry.grab_focus ();
            }
        }

        private void build_ui () {
            width_request = 420;
            add_css_class ("resources-popover");

            var root_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            root_box.margin_top = 6;
            root_box.margin_bottom = 6;
            root_box.margin_start = 6;
            root_box.margin_end = 6;

            view_stack = new Adw.ViewStack ();
            view_stack.vhomogeneous = false;
            view_stack.hexpand = true;

            var switcher = new Adw.InlineViewSwitcher ();
            switcher.stack = view_stack;
            switcher.display_mode = Adw.InlineViewSwitcherDisplayMode.BOTH;
            switcher.homogeneous = true;
            switcher.hexpand = true;
            root_box.append (switcher);

            images_page = view_stack.add_titled_with_icon (
                build_images_page (),
                "images",
                "Images",
                "image-x-generic-symbolic"
            );

            citations_page = view_stack.add_titled_with_icon (
                build_citations_page (),
                "citations",
                "Citations",
                "accessories-dictionary-symbolic"
            );

            root_box.append (view_stack);
            child = root_box;
        }

        private Gtk.Widget build_images_page () {
            var page_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);

            var toolbar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);

            var add_btn = new Gtk.Button ();
            add_btn.hexpand = true;
            add_btn.tooltip_text = "Import image files into project assets/";
            var add_content = new Adw.ButtonContent ();
            add_content.icon_name = "list-add-symbolic";
            add_content.label = "Add Image…";
            add_btn.child = add_content;
            add_btn.clicked.connect (() => {
                import_images_dialog_async.begin ();
            });
            toolbar.append (add_btn);

            var folder_btn = new Gtk.Button.from_icon_name ("folder-open-symbolic");
            folder_btn.tooltip_text = "Open Project Folder";
            folder_btn.add_css_class ("flat");
            folder_btn.clicked.connect (open_project_folder);
            toolbar.append (folder_btn);

            var refresh_btn = new Gtk.Button.from_icon_name ("view-refresh-symbolic");
            refresh_btn.tooltip_text = "Rescan Folder";
            refresh_btn.add_css_class ("flat");
            refresh_btn.clicked.connect (() => resource_manager.refresh ());
            toolbar.append (refresh_btn);

            page_box.append (toolbar);

            image_filter_entry = new Gtk.SearchEntry ();
            image_filter_entry.placeholder_text = "Filter images…";
            image_filter_entry.hexpand = true;
            image_filter_entry.search_changed.connect (populate_images_list);
            image_filter_entry.activate.connect (() => {
                var first = images_list_box.get_row_at_index (0);
                if (first != null) {
                    first.activate ();
                }
            });
            image_filter_entry.stop_search.connect (() => popdown ());
            page_box.append (image_filter_entry);

            images_stack = new Gtk.Stack ();
            images_stack.vhomogeneous = false;

            var scrolled = new Gtk.ScrolledWindow ();
            scrolled.hscrollbar_policy = Gtk.PolicyType.NEVER;
            scrolled.vscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
            scrolled.propagate_natural_height = true;
            scrolled.max_content_height = 300;

            images_list_box = new Gtk.ListBox ();
            images_list_box.selection_mode = Gtk.SelectionMode.NONE;
            images_list_box.activate_on_single_click = true;
            images_list_box.add_css_class ("recent-files-list");
            images_list_box.row_activated.connect ((row) => {
                string? rel = row.get_data<string> ("resource-rel-path");
                if (rel != null && rel.length > 0) {
                    popdown ();
                    insert_figure (rel);
                }
            });
            scrolled.child = images_list_box;
            images_stack.add_named (scrolled, "list");

            var empty_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            empty_box.margin_top = 22;
            empty_box.margin_bottom = 22;
            empty_box.margin_start = 12;
            empty_box.margin_end = 12;
            empty_box.valign = Gtk.Align.CENTER;

            var empty_icon = new Gtk.Image.from_icon_name ("image-x-generic-symbolic");
            empty_icon.pixel_size = 32;
            empty_icon.add_css_class ("dim-label");
            empty_box.append (empty_icon);

            images_empty_title = new Gtk.Label ("No Images in Folder");
            images_empty_title.add_css_class ("heading");
            images_empty_title.add_css_class ("dim-label");
            empty_box.append (images_empty_title);

            var empty_sub = new Gtk.Label ("Import PNG, JPEG, SVG, WebP, or PDF figures into assets/");
            empty_sub.wrap = true;
            empty_sub.justify = Gtk.Justification.CENTER;
            empty_sub.add_css_class ("caption");
            empty_sub.add_css_class ("dim-label");
            empty_box.append (empty_sub);

            images_stack.add_named (empty_box, "empty");
            page_box.append (images_stack);

            return page_box;
        }

        private Gtk.Widget build_citations_page () {
            var page_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);

            var toolbar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);

            var add_btn = new Gtk.Button ();
            add_btn.hexpand = true;
            add_btn.tooltip_text = "Import a LaTeX BibTeX (.bib) or Hayagriva (.yml) bibliography file";
            var add_content = new Adw.ButtonContent ();
            add_content.icon_name = "list-add-symbolic";
            add_content.label = "Add BibTeX / YAML…";
            add_btn.child = add_content;
            add_btn.clicked.connect (() => {
                import_bib_dialog_async.begin ();
            });
            toolbar.append (add_btn);

            var folder_btn = new Gtk.Button.from_icon_name ("folder-open-symbolic");
            folder_btn.tooltip_text = "Open Project Folder";
            folder_btn.add_css_class ("flat");
            folder_btn.clicked.connect (open_project_folder);
            toolbar.append (folder_btn);

            var refresh_btn = new Gtk.Button.from_icon_name ("view-refresh-symbolic");
            refresh_btn.tooltip_text = "Reload Bibliography Sources";
            refresh_btn.add_css_class ("flat");
            refresh_btn.clicked.connect (() => resource_manager.refresh ());
            toolbar.append (refresh_btn);

            page_box.append (toolbar);

            bib_sources_section = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            bib_sources_section.visible = false;

            bib_list_box = new Gtk.ListBox ();
            bib_list_box.selection_mode = Gtk.SelectionMode.NONE;
            bib_list_box.activate_on_single_click = false;
            bib_list_box.add_css_class ("recent-files-list");
            bib_sources_section.append (bib_list_box);

            bib_sources_section.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            page_box.append (bib_sources_section);

            citation_filter_entry = new Gtk.SearchEntry ();
            citation_filter_entry.placeholder_text = "Search @key, author, title, year…";
            citation_filter_entry.hexpand = true;
            citation_filter_entry.search_changed.connect (populate_citations_list);
            citation_filter_entry.activate.connect (() => {
                var first = citations_list_box.get_row_at_index (0);
                if (first != null) {
                    first.activate ();
                }
            });
            citation_filter_entry.stop_search.connect (() => popdown ());
            page_box.append (citation_filter_entry);

            citations_stack = new Gtk.Stack ();
            citations_stack.vhomogeneous = false;

            var scrolled = new Gtk.ScrolledWindow ();
            scrolled.hscrollbar_policy = Gtk.PolicyType.NEVER;
            scrolled.vscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
            scrolled.propagate_natural_height = true;
            scrolled.max_content_height = 260;

            citations_list_box = new Gtk.ListBox ();
            citations_list_box.selection_mode = Gtk.SelectionMode.NONE;
            citations_list_box.activate_on_single_click = true;
            citations_list_box.add_css_class ("recent-files-list");
            citations_list_box.row_activated.connect ((row) => {
                var entry = row.get_data<CitationEntry> ("citation-entry");
                if (entry != null) {
                    popdown ();
                    insert_citation (entry);
                }
            });
            scrolled.child = citations_list_box;
            citations_stack.add_named (scrolled, "list");

            var empty_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            empty_box.margin_top = 22;
            empty_box.margin_bottom = 22;
            empty_box.margin_start = 12;
            empty_box.margin_end = 12;
            empty_box.valign = Gtk.Align.CENTER;

            var empty_icon = new Gtk.Image.from_icon_name ("accessories-dictionary-symbolic");
            empty_icon.pixel_size = 32;
            empty_icon.add_css_class ("dim-label");
            empty_box.append (empty_icon);

            citations_empty_title = new Gtk.Label ("No Citation Sources");
            citations_empty_title.add_css_class ("heading");
            citations_empty_title.add_css_class ("dim-label");
            empty_box.append (citations_empty_title);

            citations_empty_subtitle = new Gtk.Label (
                "Add a LaTeX .bib or Hayagriva .yml bibliography file to insert and auto-complete @citations"
            );
            citations_empty_subtitle.wrap = true;
            citations_empty_subtitle.justify = Gtk.Justification.CENTER;
            citations_empty_subtitle.add_css_class ("caption");
            citations_empty_subtitle.add_css_class ("dim-label");
            empty_box.append (citations_empty_subtitle);

            citations_stack.add_named (empty_box, "empty");
            page_box.append (citations_stack);

            return page_box;
        }

        private void update_badges () {
            if (images_page != null) {
                images_page.badge_number = (uint) resource_manager.get_images ().length;
            }
            if (citations_page != null) {
                citations_page.badge_number = (uint) resource_manager.get_citations ().length;
            }
        }

        private void reload_all () {
            update_badges ();
            populate_images_list ();
            populate_bib_sources_list ();
            populate_citations_list ();
        }

        private string get_buffer_snapshot () {
            Gtk.TextIter start, end;
            buffer.get_bounds (out start, out end);
            return buffer.get_text (start, end, false);
        }

        private static void clear_list_box (Gtk.ListBox box) {
            Gtk.Widget? child_row = box.get_first_child ();
            while (child_row != null) {
                var next = child_row.get_next_sibling ();
                box.remove (child_row);
                child_row = next;
            }
        }

        private void populate_images_list () {
            clear_list_box (images_list_box);

            var images = resource_manager.get_images ();
            string query = image_filter_entry.text.strip ().casefold ();
            string doc_text = get_buffer_snapshot ();
            int matched = 0;

            for (int i = 0; i < images.length; i++) {
                var item = images[i];
                if (query.length > 0 && !item.rel_path.casefold ().contains (query)) {
                    continue;
                }
                bool in_doc = doc_text.contains ("\"%s\"".printf (item.rel_path));
                images_list_box.append (create_image_row (item, in_doc));
                matched++;
            }

            if (matched > 0) {
                images_stack.visible_child_name = "list";
            } else {
                images_empty_title.label = (images.length > 0)
                    ? "No Matching Images"
                    : "No Images in Folder";
                images_stack.visible_child_name = "empty";
            }
        }

        private Gtk.ListBoxRow create_image_row (ResourceItem item, bool in_doc) {
            var row = new Gtk.ListBoxRow ();
            row.activatable = true;
            row.tooltip_text = "Click to insert #figure(image(\"%s\"))".printf (item.rel_path);
            row.set_data_full ("resource-rel-path", item.rel_path.dup (), free);

            var hbox = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            hbox.margin_top = 5;
            hbox.margin_bottom = 5;
            hbox.margin_start = 6;
            hbox.margin_end = 4;

            hbox.append (create_thumbnail_widget (item));

            var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            labels_box.hexpand = true;
            labels_box.valign = Gtk.Align.CENTER;

            var title_label = new Gtk.Label (item.rel_path);
            title_label.xalign = 0.0f;
            title_label.ellipsize = Pango.EllipsizeMode.MIDDLE;
            labels_box.append (title_label);

            string size_str = GLib.format_size ((uint64) int64.max (0, item.size_bytes));
            string sub_text = in_doc ? "%s · Referenced".printf (size_str) : size_str;
            var sub_label = new Gtk.Label (sub_text);
            sub_label.xalign = 0.0f;
            sub_label.add_css_class ("caption");
            sub_label.add_css_class ("dim-label");
            labels_box.append (sub_label);

            hbox.append (labels_box);

            string rel_copy = item.rel_path;
            var inline_btn = new Gtk.Button.with_label ("#image");
            inline_btn.valign = Gtk.Align.CENTER;
            inline_btn.tooltip_text = "Insert inline #image(\"%s\")".printf (rel_copy);
            inline_btn.add_css_class ("flat");
            inline_btn.add_css_class ("caption");
            inline_btn.add_css_class ("monospace");
            inline_btn.clicked.connect (() => {
                popdown ();
                insert_image (rel_copy);
            });
            hbox.append (inline_btn);

            var reveal_btn = new Gtk.Button.from_icon_name ("folder-open-symbolic");
            reveal_btn.valign = Gtk.Align.CENTER;
            reveal_btn.tooltip_text = "Show in Files";
            reveal_btn.add_css_class ("flat");
            reveal_btn.add_css_class ("circular");
            reveal_btn.clicked.connect (() => reveal_in_files (item.file));
            hbox.append (reveal_btn);

            var trash_btn = new Gtk.Button.from_icon_name ("user-trash-symbolic");
            trash_btn.valign = Gtk.Align.CENTER;
            trash_btn.tooltip_text = "Move to Trash";
            trash_btn.add_css_class ("flat");
            trash_btn.add_css_class ("circular");
            trash_btn.clicked.connect (() => remove_resource_item (item));
            hbox.append (trash_btn);

            row.child = hbox;
            return row;
        }

        private Gtk.Widget create_thumbnail_widget (ResourceItem item) {
            var frame = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            frame.set_size_request (36, 36);
            frame.valign = Gtk.Align.CENTER;
            frame.halign = Gtk.Align.CENTER;
            frame.overflow = Gtk.Overflow.HIDDEN;
            frame.add_css_class ("resource-thumb");

            string lower = item.rel_path.down ();
            if (!lower.has_suffix (".pdf") && item.size_bytes > 0 && item.size_bytes <= 15 * 1024 * 1024) {
                string cache_key = "%s:%s".printf (
                    item.file.get_path () ?? item.rel_path,
                    item.size_bytes.to_string ()
                );
                Gdk.Texture? tex = thumb_cache.lookup (cache_key);
                if (tex == null) {
                    try {
                        tex = Gdk.Texture.from_file (item.file);
                        thumb_cache.insert (cache_key, tex);
                    } catch (Error e) {
                        tex = null;
                    }
                }
                if (tex != null) {
                    var pic = new Gtk.Picture.for_paintable (tex);
                    pic.content_fit = Gtk.ContentFit.COVER;
                    pic.can_shrink = true;
                    pic.hexpand = true;
                    pic.vexpand = true;
                    frame.append (pic);
                    return frame;
                }
            }

            string icon = lower.has_suffix (".pdf")
                ? "x-office-document-symbolic"
                : "image-x-generic-symbolic";
            var fallback = new Gtk.Image.from_icon_name (icon);
            fallback.pixel_size = 18;
            fallback.hexpand = true;
            fallback.vexpand = true;
            fallback.add_css_class ("dim-label");
            frame.append (fallback);
            return frame;
        }

        private void populate_bib_sources_list () {
            clear_list_box (bib_list_box);

            var bibs = resource_manager.get_bibliographies ();
            bib_sources_section.visible = bibs.length > 0;
            if (bibs.length == 0) {
                return;
            }

            string doc_text = get_buffer_snapshot ();
            for (int i = 0; i < bibs.length; i++) {
                var bib = bibs[i];
                bool in_doc = doc_text.contains ("\"%s\"".printf (bib.rel_path)) &&
                              doc_text.contains ("bibliography");
                bib_list_box.append (create_bib_source_row (bib, in_doc));
            }
        }

        private Gtk.ListBoxRow create_bib_source_row (ResourceItem bib, bool in_doc) {
            var row = new Gtk.ListBoxRow ();
            row.activatable = false;

            var hbox = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            hbox.margin_top = 4;
            hbox.margin_bottom = 4;
            hbox.margin_start = 6;
            hbox.margin_end = 4;

            var icon = new Gtk.Image.from_icon_name ("accessories-dictionary-symbolic");
            icon.valign = Gtk.Align.CENTER;
            icon.add_css_class ("dim-label");
            hbox.append (icon);

            var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            labels_box.hexpand = true;
            labels_box.valign = Gtk.Align.CENTER;

            var title_label = new Gtk.Label (bib.rel_path);
            title_label.xalign = 0.0f;
            title_label.ellipsize = Pango.EllipsizeMode.MIDDLE;
            labels_box.append (title_label);

            string count_str = "%d %s".printf (
                bib.citation_count,
                bib.citation_count == 1 ? "entry" : "entries"
            );
            string sub = in_doc ? "%s · Linked in document".printf (count_str) : count_str;
            var sub_label = new Gtk.Label (sub);
            sub_label.xalign = 0.0f;
            sub_label.add_css_class ("caption");
            sub_label.add_css_class ("dim-label");
            labels_box.append (sub_label);

            hbox.append (labels_box);

            string rel_copy = bib.rel_path;
            var bib_btn = new Gtk.Button.with_label ("#bibliography");
            bib_btn.valign = Gtk.Align.CENTER;
            bib_btn.tooltip_text = "Insert #bibliography(\"%s\")".printf (rel_copy);
            bib_btn.add_css_class ("caption");
            bib_btn.add_css_class ("monospace");
            if (!in_doc) {
                bib_btn.add_css_class ("suggested-action");
            } else {
                bib_btn.add_css_class ("flat");
            }
            bib_btn.clicked.connect (() => {
                popdown ();
                insert_bibliography (rel_copy);
            });
            hbox.append (bib_btn);

            var reveal_btn = new Gtk.Button.from_icon_name ("folder-open-symbolic");
            reveal_btn.valign = Gtk.Align.CENTER;
            reveal_btn.tooltip_text = "Show in Files";
            reveal_btn.add_css_class ("flat");
            reveal_btn.add_css_class ("circular");
            reveal_btn.clicked.connect (() => reveal_in_files (bib.file));
            hbox.append (reveal_btn);

            var trash_btn = new Gtk.Button.from_icon_name ("user-trash-symbolic");
            trash_btn.valign = Gtk.Align.CENTER;
            trash_btn.tooltip_text = "Move to Trash";
            trash_btn.add_css_class ("flat");
            trash_btn.add_css_class ("circular");
            trash_btn.clicked.connect (() => remove_resource_item (bib));
            hbox.append (trash_btn);

            row.child = hbox;
            return row;
        }

        private void populate_citations_list () {
            clear_list_box (citations_list_box);

            var citations = resource_manager.get_citations ();
            var bibs = resource_manager.get_bibliographies ();
            string query = citation_filter_entry.text.strip ().casefold ();
            int matched = 0;

            for (int i = 0; i < citations.length; i++) {
                var entry = citations[i];
                if (query.length > 0) {
                    bool hit = entry.key.casefold ().contains (query) ||
                               entry.title.casefold ().contains (query) ||
                               entry.author.casefold ().contains (query) ||
                               entry.year.casefold ().contains (query);
                    if (!hit) {
                        continue;
                    }
                }

                citations_list_box.append (create_citation_row (entry, bibs.length > 1));
                matched++;
            }

            if (matched > 0) {
                citations_stack.visible_child_name = "list";
            } else {
                if (bibs.length > 0) {
                    citations_empty_title.label = (citations.length > 0)
                        ? "No Matching Citations"
                        : "No Entries in Bibliography";
                    citations_empty_subtitle.label = (citations.length > 0)
                        ? "Try searching by citation key, author surname, title, or year"
                        : "Add @article{...} or Hayagriva entries to your bibliography file";
                } else {
                    citations_empty_title.label = "No Citation Sources";
                    citations_empty_subtitle.label =
                        "Add a LaTeX .bib or Hayagriva .yml bibliography file to insert and auto-complete @citations";
                }
                citations_stack.visible_child_name = "empty";
            }
        }

        private Gtk.ListBoxRow create_citation_row (CitationEntry entry, bool show_source_file) {
            var row = new Gtk.ListBoxRow ();
            row.activatable = true;
            row.tooltip_text = "Insert %s".printf (entry.get_typst_citation_expr ());
            row.set_data_full ("citation-entry", entry.ref (), (p) => ((Object) p).unref ());

            var vbox = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            vbox.margin_top = 5;
            vbox.margin_bottom = 5;
            vbox.margin_start = 8;
            vbox.margin_end = 8;

            var top_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);

            var key_label = new Gtk.Label ("@%s".printf (entry.key));
            key_label.xalign = 0.0f;
            key_label.hexpand = true;
            key_label.ellipsize = Pango.EllipsizeMode.END;
            key_label.add_css_class ("monospace");
            key_label.add_css_class ("citation-key");
            top_row.append (key_label);

            if (entry.year.length > 0) {
                var year_label = new Gtk.Label (entry.year);
                year_label.add_css_class ("caption");
                year_label.add_css_class ("dim-label");
                year_label.add_css_class ("numeric");
                top_row.append (year_label);
            }

            vbox.append (top_row);

            if (entry.title.length > 0) {
                var title_label = new Gtk.Label (entry.title);
                title_label.xalign = 0.0f;
                title_label.ellipsize = Pango.EllipsizeMode.END;
                vbox.append (title_label);
            }

            string meta = entry.short_author;
            if (show_source_file) {
                meta = (meta.length > 0)
                    ? "%s · %s".printf (meta, entry.source_rel_path)
                    : entry.source_rel_path;
            } else if (meta.length == 0 && entry.entry_type.length > 0) {
                meta = entry.entry_type;
            }

            if (meta.length > 0) {
                var meta_label = new Gtk.Label (meta);
                meta_label.xalign = 0.0f;
                meta_label.ellipsize = Pango.EllipsizeMode.END;
                meta_label.add_css_class ("caption");
                meta_label.add_css_class ("dim-label");
                vbox.append (meta_label);
            }

            row.child = vbox;
            return row;
        }

        private async void import_images_dialog_async () {
            var parent_win = get_root () as Gtk.Window;
            popdown ();

            var dialog = new Gtk.FileDialog ();
            dialog.title = "Import Images";

            var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
            var img_filter = new Gtk.FileFilter ();
            img_filter.name = "Images & Figures (*.png, *.jpg, *.svg, *.webp, *.gif, *.pdf)";
            img_filter.add_pattern ("*.png");
            img_filter.add_pattern ("*.jpg");
            img_filter.add_pattern ("*.jpeg");
            img_filter.add_pattern ("*.svg");
            img_filter.add_pattern ("*.webp");
            img_filter.add_pattern ("*.gif");
            img_filter.add_pattern ("*.pdf");
            filters.append (img_filter);

            var all_filter = new Gtk.FileFilter ();
            all_filter.name = "All Files";
            all_filter.add_pattern ("*");
            filters.append (all_filter);

            dialog.filters = filters;
            dialog.default_filter = img_filter;

            try {
                var selected = yield dialog.open_multiple (parent_win, null);
                uint count = selected.get_n_items ();
                int imported = 0;
                ResourceItem? last_item = null;

                for (uint i = 0; i < count; i++) {
                    var file = selected.get_item (i) as File;
                    if (file != null) {
                        last_item = yield resource_manager.import_image_async (file);
                        if (last_item != null) {
                            imported++;
                        }
                    }
                }

                if (imported == 1 && last_item != null) {
                    toast_requested ("Imported %s".printf (last_item.rel_path));
                } else if (imported > 1) {
                    toast_requested ("Imported %d images".printf (imported));
                }

                if (imported > 0 && get_parent () != null && get_parent ().get_mapped ()) {
                    view_stack.visible_child_name = "images";
                    popup ();
                }
            } catch (Gtk.DialogError.DISMISSED e) {
                // User cancelled
            } catch (Error e) {
                toast_requested ("Could not import image: %s".printf (e.message));
            }
        }

        private async void import_bib_dialog_async () {
            var parent_win = get_root () as Gtk.Window;
            popdown ();

            var dialog = new Gtk.FileDialog ();
            dialog.title = "Import Bibliography Source";

            var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
            var bib_filter = new Gtk.FileFilter ();
            bib_filter.name = "Bibliography Files (*.bib, *.yml, *.yaml)";
            bib_filter.add_pattern ("*.bib");
            bib_filter.add_pattern ("*.yml");
            bib_filter.add_pattern ("*.yaml");
            filters.append (bib_filter);

            var all_filter = new Gtk.FileFilter ();
            all_filter.name = "All Files";
            all_filter.add_pattern ("*");
            filters.append (all_filter);

            dialog.filters = filters;
            dialog.default_filter = bib_filter;

            try {
                var file = yield dialog.open (parent_win, null);
                if (file != null) {
                    var item = yield resource_manager.import_bibliography_async (file);
                    if (item != null) {
                        toast_requested (
                            "Imported %s (%d %s)".printf (
                                item.rel_path,
                                item.citation_count,
                                item.citation_count == 1 ? "citation" : "citations"
                            )
                        );
                    }
                    if (get_parent () != null && get_parent ().get_mapped ()) {
                        view_stack.visible_child_name = "citations";
                        popup ();
                    }
                }
            } catch (Gtk.DialogError.DISMISSED e) {
                // User cancelled
            } catch (Error e) {
                toast_requested ("Could not import bibliography: %s".printf (e.message));
            }
        }

        private void open_project_folder () {
            string dir = resource_manager.root_directory;
            if (dir.length == 0) {
                return;
            }
            DirUtils.create_with_parents (dir, 0755);
            var parent_win = get_root () as Gtk.Window;
            popdown ();
            var launcher = new Gtk.FileLauncher (File.new_for_path (dir));
            launcher.launch.begin (parent_win, null, (obj, res) => {
                try {
                    launcher.launch.end (res);
                } catch (Error e) {
                    toast_requested ("Could not open folder: %s".printf (e.message));
                }
            });
        }

        private void reveal_in_files (File file) {
            var parent_win = get_root () as Gtk.Window;
            popdown ();
            var launcher = new Gtk.FileLauncher (file);
            launcher.open_containing_folder.begin (parent_win, null, (obj, res) => {
                try {
                    launcher.open_containing_folder.end (res);
                } catch (Error e) {
                    toast_requested ("Could not reveal file: %s".printf (e.message));
                }
            });
        }

        private void remove_resource_item (ResourceItem item) {
            try {
                resource_manager.remove_resource (item);
                toast_requested ("Moved %s to Trash".printf (item.display_name));
            } catch (Error e) {
                toast_requested ("Could not remove %s: %s".printf (item.display_name, e.message));
            }
        }
    }
}
