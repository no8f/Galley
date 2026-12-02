namespace Galley {

    public class SpellLanguageInfo : Object {
        public string code { get; construct; }
        public string name { get; construct; }
        public string group { get; construct; }

        public SpellLanguageInfo (string code, string name, string group) {
            Object (code: code, name: name, group: group);
        }
    }

    public class MultiSpellChecker : Object {
        private const int LINES_PER_IDLE_CHUNK = 100;
        private const int MAX_SUGGESTIONS = 8;

        private unowned GtkSource.View view;
        private GtkSource.Buffer buffer;
        private GLib.Settings settings;

        private Gtk.TextTag misspelled_tag;
        private Gtk.TextMark? target_start_mark = null;
        private Gtk.TextMark? target_end_mark = null;
        private string current_misspelled_word = "";

        private GenericArray<SpellLanguageInfo> available_languages = new GenericArray<SpellLanguageInfo> ();
        private GenericArray<string> active_codes = new GenericArray<string> ();
        private GenericArray<Spelling.Dictionary> active_dicts = new GenericArray<Spelling.Dictionary> ();
        private string extra_word_chars = "";

        private SimpleActionGroup action_group;
        private SimpleAction add_action;
        private SimpleAction ignore_action;
        private SimpleAction correct_action;
        private GenericArray<SimpleAction> lang_actions = new GenericArray<SimpleAction> ();

        private GLib.Menu root_menu;
        private GLib.Menu corrections_section;
        private GLib.Menu languages_submenu;

        private bool _enabled = true;
        private bool syncing_settings = false;

        private int dirty_start_line = -1;
        private int dirty_end_line = -1;
        private uint debounce_source_id = 0;
        private uint chunk_idle_id = 0;

        public signal void changed ();

        public bool enabled {
            get { return _enabled; }
        }

        public MultiSpellChecker (GtkSource.View view, GtkSource.Buffer buffer, GLib.Settings settings) {
            this.view = view;
            this.buffer = buffer;
            this.settings = settings;

            misspelled_tag = buffer.create_tag (
                "typst-misspelled",
                "underline", Pango.Underline.ERROR,
                null
            );
            Gdk.RGBA err_rgba = { 0.878431f, 0.105882f, 0.141176f, 1.0f };
            misspelled_tag.underline_rgba = err_rgba;

            load_available_languages ();
            setup_actions_and_menu ();
            connect_buffer_and_view ();
            sync_from_settings ();

            settings.changed["spell-check"].connect (sync_from_settings);
            settings.changed["spell-check-languages"].connect (sync_from_settings);
            settings.changed["spell-check-language"].connect (sync_from_settings);
        }

        public override void dispose () {
            cancel_scheduled_checks ();
            base.dispose ();
        }

        public GenericArray<SpellLanguageInfo> get_available_languages () {
            return available_languages;
        }

        public bool has_installed_dictionaries () {
            return available_languages.length > 0;
        }

        public bool is_language_active (string code) {
            for (int i = 0; i < active_codes.length; i++) {
                if (active_codes[i] == code) {
                    return true;
                }
            }
            return false;
        }

        public string[] get_active_codes () {
            string[] result = new string[active_codes.length];
            for (int i = 0; i < active_codes.length; i++) {
                result[i] = active_codes[i];
            }
            return result;
        }

        public void toggle_language (string code) {
            if (code.length == 0) {
                return;
            }

            var updated = new GenericArray<string> ();
            bool was_active = false;

            if (_enabled) {
                for (int i = 0; i < active_codes.length; i++) {
                    if (active_codes[i] == code) {
                        was_active = true;
                    } else {
                        updated.add (active_codes[i]);
                    }
                }
            } else {
                string[] stored = settings.get_strv ("spell-check-languages");
                foreach (unowned string s in stored) {
                    if (s.length > 0 && s != code) {
                        updated.add (s);
                    }
                }
            }

            syncing_settings = true;
            if (was_active) {
                if (updated.length == 0) {
                    settings.set_strv ("spell-check-languages", {});
                    settings.set_boolean ("spell-check", false);
                } else {
                    settings.set_strv ("spell-check-languages", to_strv (updated));
                }
            } else {
                updated.add (code);
                settings.set_strv ("spell-check-languages", to_strv (updated));
                if (!_enabled) {
                    settings.set_boolean ("spell-check", true);
                }
            }
            syncing_settings = false;

            sync_from_settings ();
        }

        public string get_status_label () {
            if (available_languages.length == 0) {
                return "No Dictionaries";
            }
            if (!_enabled || active_codes.length == 0) {
                return "Spelling Off";
            }
            if (active_codes.length == 1) {
                return get_language_display_name (active_codes[0]);
            }

            // Multiple active languages: use concise base names if distinct, else codes
            var short_names = new GenericArray<string> ();
            var seen_short = new GenericSet<string> (str_hash, str_equal);
            bool collision = false;

            for (int i = 0; i < active_codes.length; i++) {
                string full = get_language_display_name (active_codes[i]);
                int paren = full.index_of_char ('(');
                string base_name = (paren > 0) ? full.substring (0, paren).strip () : full;
                if (seen_short.contains (base_name)) {
                    collision = true;
                    break;
                }
                seen_short.add (base_name);
                short_names.add (base_name);
            }

            if (!collision && short_names.length <= 3) {
                var sb = new StringBuilder ();
                for (int i = 0; i < short_names.length; i++) {
                    if (i > 0) {
                        sb.append (" + ");
                    }
                    sb.append (short_names[i]);
                }
                return sb.str;
            }

            if (active_codes.length <= 3) {
                var sb = new StringBuilder ();
                for (int i = 0; i < active_codes.length; i++) {
                    if (i > 0) {
                        sb.append (" + ");
                    }
                    sb.append (active_codes[i]);
                }
                return sb.str;
            }

            return "%d Languages".printf (active_codes.length);
        }

        public string get_status_tooltip () {
            if (available_languages.length == 0) {
                return "No spell-checking dictionaries installed";
            }
            if (!_enabled || active_codes.length == 0) {
                return "Spell checking is turned off (click to configure languages)";
            }

            var sb = new StringBuilder ("Spell checking: ");
            for (int i = 0; i < active_codes.length; i++) {
                if (i > 0) {
                    sb.append (", ");
                }
                sb.append ("%s (%s)".printf (
                    get_language_display_name (active_codes[i]),
                    active_codes[i]
                ));
            }
            return sb.str;
        }

        public string get_language_display_name (string code) {
            for (int i = 0; i < available_languages.length; i++) {
                if (available_languages[i].code == code) {
                    return available_languages[i].name;
                }
            }
            return code;
        }

        public void invalidate_all () {
            cancel_scheduled_checks ();

            Gtk.TextIter start, end;
            buffer.get_bounds (out start, out end);

            if (!_enabled || active_dicts.length == 0) {
                buffer.remove_tag (misspelled_tag, start, end);
                return;
            }

            dirty_start_line = 0;
            dirty_end_line = int.max (0, buffer.get_line_count () - 1);
            schedule_chunk_idle ();
        }

        private void load_available_languages () {
            available_languages.remove_range (0, available_languages.length);
            var provider = Spelling.Provider.get_default ();
            var langs = provider.list_languages ();
            uint n = langs.get_n_items ();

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
                string group = lang.get_group () ?? "";
                available_languages.add (new SpellLanguageInfo (code, name, group));
            }

            available_languages.sort ((a, b) => {
                return a.name.collate (b.name);
            });
        }

        private void sync_from_settings () {
            if (syncing_settings) {
                return;
            }

            _enabled = settings.get_boolean ("spell-check");
            var provider = Spelling.Provider.get_default ();

            active_codes.remove_range (0, active_codes.length);
            active_dicts.remove_range (0, active_dicts.length);
            var seen = new GenericSet<string> (str_hash, str_equal);

            string[] configured = settings.get_strv ("spell-check-languages");
            if (configured.length == 0) {
                string legacy = settings.get_string ("spell-check-language");
                if (legacy.length > 0) {
                    configured = { legacy };
                } else {
                    string? def_code = provider.get_default_code ();
                    if (def_code != null && def_code.length > 0 && provider.supports_language (def_code)) {
                        configured = { def_code };
                    } else if (available_languages.length > 0) {
                        configured = { available_languages[0].code };
                    }
                }
            }

            foreach (unowned string code in configured) {
                if (code.length == 0 || seen.contains (code)) {
                    continue;
                }
                if (!provider.supports_language (code)) {
                    continue;
                }
                var dict = provider.load_dictionary (code);
                if (dict != null) {
                    seen.add (code);
                    active_codes.add (code);
                    active_dicts.add (dict);
                }
            }

            // Collect union of extra word characters across all active dictionaries
            var extra_sb = new StringBuilder ();
            for (int i = 0; i < active_dicts.length; i++) {
                unowned string extra = active_dicts[i].get_extra_word_chars ();
                if (extra != null && extra.length > 0) {
                    int idx = 0;
                    unichar ch;
                    while (extra.get_next_char (ref idx, out ch)) {
                        string s = ch.to_string ();
                        if (!extra_sb.str.contains (s)) {
                            extra_sb.append_unichar (ch);
                        }
                    }
                }
            }
            extra_word_chars = extra_sb.str;

            update_language_action_states ();
            invalidate_all ();
            changed ();
        }

        private void setup_actions_and_menu () {
            action_group = new SimpleActionGroup ();

            var enabled_action = settings.create_action ("spell-check");
            action_group.add_action (enabled_action);

            add_action = new SimpleAction ("add", null);
            add_action.set_enabled (false);
            add_action.activate.connect (() => {
                if (current_misspelled_word.length > 0 && active_dicts.length > 0) {
                    active_dicts[0].add_word (current_misspelled_word);
                    invalidate_all ();
                }
            });
            action_group.add_action (add_action);

            ignore_action = new SimpleAction ("ignore", null);
            ignore_action.set_enabled (false);
            ignore_action.activate.connect (() => {
                if (current_misspelled_word.length > 0) {
                    for (int i = 0; i < active_dicts.length; i++) {
                        active_dicts[i].ignore_word (current_misspelled_word);
                    }
                    invalidate_all ();
                }
            });
            action_group.add_action (ignore_action);

            correct_action = new SimpleAction ("correct", VariantType.STRING);
            correct_action.set_enabled (false);
            correct_action.activate.connect ((param) => {
                if (param == null || target_start_mark == null || target_end_mark == null) {
                    return;
                }
                string replacement = param.get_string ();
                Gtk.TextIter s_iter, e_iter;
                buffer.get_iter_at_mark (out s_iter, target_start_mark);
                buffer.get_iter_at_mark (out e_iter, target_end_mark);

                buffer.begin_user_action ();
                buffer.delete (ref s_iter, ref e_iter);
                buffer.insert (ref s_iter, replacement, replacement.length);
                buffer.end_user_action ();
            });
            action_group.add_action (correct_action);

            root_menu = new GLib.Menu ();
            var outer_section = new GLib.Menu ();

            corrections_section = new GLib.Menu ();
            outer_section.append_section (null, corrections_section);

            var add_item = new GLib.MenuItem ("Add to Dictionary", "spelling.add");
            add_item.set_attribute ("hidden-when", "s", "action-disabled");
            outer_section.append_item (add_item);

            var ignore_item = new GLib.MenuItem ("Ignore", "spelling.ignore");
            ignore_item.set_attribute ("hidden-when", "s", "action-disabled");
            outer_section.append_item (ignore_item);

            outer_section.append ("Check Spelling", "spelling.spell-check");

            languages_submenu = new GLib.Menu ();
            for (int i = 0; i < available_languages.length; i++) {
                var info = available_languages[i];
                string action_name = "lang-%d".printf (i);
                string code_copy = info.code;

                var act = new SimpleAction.stateful (
                    action_name,
                    null,
                    new Variant.boolean (false)
                );
                act.change_state.connect ((val) => {
                    toggle_language (code_copy);
                });
                action_group.add_action (act);
                lang_actions.add (act);

                languages_submenu.append (
                    "%s (%s)".printf (info.name, info.code),
                    "spelling.%s".printf (action_name)
                );
            }

            if (available_languages.length > 0) {
                outer_section.append_submenu ("Languages", languages_submenu);
            }

            root_menu.append_section (null, outer_section);

            view.insert_action_group ("spelling", action_group);
            view.extra_menu = root_menu;
        }

        private void update_language_action_states () {
            for (int i = 0; i < available_languages.length && i < lang_actions.length; i++) {
                bool active = _enabled && is_language_active (available_languages[i].code);
                lang_actions[i].set_state (new Variant.boolean (active));
            }
        }

        private void connect_buffer_and_view () {
            buffer.insert_text.connect_after ((ref pos, new_text, new_text_length) => {
                int end_line = pos.get_line ();
                int newlines = 0;
                for (int i = 0; i < new_text_length; i++) {
                    if (new_text[i] == '\n') {
                        newlines++;
                    }
                }
                mark_lines_dirty (int.max (0, end_line - newlines), end_line);
            });

            buffer.delete_range.connect_after ((start, end) => {
                mark_lines_dirty (start.get_line (), end.get_line ());
            });

            buffer.highlight_updated.connect ((start, end) => {
                mark_lines_dirty (start.get_line (), end.get_line ());
            });

            buffer.cursor_moved.connect (() => {
                Gtk.TextIter cursor;
                buffer.get_iter_at_mark (out cursor, buffer.get_insert ());
                update_context_menu_at_iter (cursor);
            });

            // Update context menu suggestions right before right-click opens GtkTextView's menu
            var right_click = new Gtk.GestureClick ();
            right_click.button = Gdk.BUTTON_SECONDARY;
            right_click.propagation_phase = Gtk.PropagationPhase.CAPTURE;
            right_click.pressed.connect ((n_press, x, y) => {
                int bx, by;
                view.window_to_buffer_coords (Gtk.TextWindowType.WIDGET, (int) x, (int) y, out bx, out by);
                Gtk.TextIter iter;
                if (view.get_iter_at_location (out iter, bx, by)) {
                    update_context_menu_at_iter (iter);
                }
            });
            view.add_controller (right_click);
        }

        private void mark_lines_dirty (int start_line, int end_line) {
            if (!_enabled || active_dicts.length == 0) {
                return;
            }

            int total = int.max (0, buffer.get_line_count () - 1);
            int s = start_line.clamp (0, total);
            int e = end_line.clamp (s, total);

            if (dirty_start_line < 0 || s < dirty_start_line) {
                dirty_start_line = s;
            }
            if (dirty_end_line < 0 || e > dirty_end_line) {
                dirty_end_line = e;
            }

            if (debounce_source_id != 0) {
                Source.remove (debounce_source_id);
            }
            debounce_source_id = Timeout.add (180, () => {
                debounce_source_id = 0;
                schedule_chunk_idle ();
                return Source.REMOVE;
            });
        }

        private void schedule_chunk_idle () {
            if (chunk_idle_id != 0 || dirty_start_line < 0) {
                return;
            }
            chunk_idle_id = Idle.add (() => {
                if (!_enabled || active_dicts.length == 0 || dirty_start_line < 0) {
                    dirty_start_line = -1;
                    dirty_end_line = -1;
                    chunk_idle_id = 0;
                    return Source.REMOVE;
                }

                int max_line = int.max (0, buffer.get_line_count () - 1);
                int s = dirty_start_line.clamp (0, max_line);
                int target_end = dirty_end_line.clamp (s, max_line);
                int chunk_end = int.min (target_end, s + LINES_PER_IDLE_CHUNK - 1);

                check_line_range (s, chunk_end);

                if (chunk_end >= target_end) {
                    dirty_start_line = -1;
                    dirty_end_line = -1;
                    chunk_idle_id = 0;
                    return Source.REMOVE;
                } else {
                    dirty_start_line = chunk_end + 1;
                    return Source.CONTINUE;
                }
            });
        }

        private void cancel_scheduled_checks () {
            if (debounce_source_id != 0) {
                Source.remove (debounce_source_id);
                debounce_source_id = 0;
            }
            if (chunk_idle_id != 0) {
                Source.remove (chunk_idle_id);
                chunk_idle_id = 0;
            }
            dirty_start_line = -1;
            dirty_end_line = -1;
        }

        private void check_line_range (int start_line, int end_line) {
            Gtk.TextIter range_start, range_end;
            buffer.get_iter_at_line (out range_start, start_line);
            buffer.get_iter_at_line (out range_end, end_line);
            if (!range_end.ends_line ()) {
                range_end.forward_to_line_end ();
            }

            buffer.ensure_highlight (range_start, range_end);
            buffer.remove_tag (misspelled_tag, range_start, range_end);

            Gtk.TextIter cur = range_start;
            while (cur.compare (range_end) < 0) {
                if (buffer.iter_has_context_class (cur, "no-spell-check")) {
                    if (!buffer.iter_forward_to_context_class_toggle (ref cur, "no-spell-check")) {
                        break;
                    }
                    continue;
                }

                Gtk.TextIter span_end = cur;
                if (buffer.iter_forward_to_context_class_toggle (ref span_end, "no-spell-check")) {
                    if (span_end.compare (range_end) > 0) {
                        span_end = range_end;
                    }
                } else {
                    span_end = range_end;
                }

                check_text_span (cur, span_end);
                cur = span_end;
            }
        }

        private void check_text_span (Gtk.TextIter span_start, Gtk.TextIter span_end) {
            string slice = buffer.get_slice (span_start, span_end, true);
            int base_offset = span_start.get_offset ();

            int byte_idx = 0;
            int char_idx = 0;
            unichar ch;

            bool in_token = false;
            int tok_start_byte = 0;
            int tok_start_char = 0;
            bool has_alpha = false;
            bool has_digit = false;
            bool has_underscore = false;
            bool has_hyphen = false;

            int cur_char_start_byte = 0;
            while (slice.get_next_char (ref byte_idx, out ch)) {
                bool is_letter = ch.isalpha () || ch.ismark ();
                bool is_num = ch.isdigit ();
                bool is_under = (ch == '_');
                bool is_inner_connector = false;

                if (in_token && !is_letter && !is_num && !is_under) {
                    bool is_extra = extra_word_chars.length > 0 &&
                                    extra_word_chars.index_of (ch.to_string ()) >= 0;
                    if (ch == '\'' || ch == 0x2019 || ch == '-' || is_extra) {
                        int peek_idx = byte_idx;
                        unichar next_ch;
                        if (slice.get_next_char (ref peek_idx, out next_ch) && next_ch.isalpha ()) {
                            is_inner_connector = true;
                        }
                    }
                }

                if (is_letter || is_num || is_under || is_inner_connector) {
                    if (!in_token) {
                        in_token = true;
                        tok_start_byte = cur_char_start_byte;
                        tok_start_char = char_idx;
                        has_alpha = false;
                        has_digit = false;
                        has_underscore = false;
                        has_hyphen = false;
                    }
                    if (is_letter) has_alpha = true;
                    if (is_num) has_digit = true;
                    if (is_under) has_underscore = true;
                    if (ch == '-') has_hyphen = true;
                } else if (in_token) {
                    evaluate_token (
                        slice,
                        tok_start_byte,
                        cur_char_start_byte,
                        base_offset + tok_start_char,
                        base_offset + char_idx,
                        has_alpha,
                        has_digit,
                        has_underscore,
                        has_hyphen
                    );
                    in_token = false;
                }

                char_idx++;
                cur_char_start_byte = byte_idx;
            }

            if (in_token) {
                evaluate_token (
                    slice,
                    tok_start_byte,
                    slice.length,
                    base_offset + tok_start_char,
                    base_offset + char_idx,
                    has_alpha,
                    has_digit,
                    has_underscore,
                    has_hyphen
                );
            }
        }

        private void evaluate_token (
            string slice,
            int start_byte,
            int end_byte,
            int start_offset,
            int end_offset,
            bool has_alpha,
            bool has_digit,
            bool has_underscore,
            bool has_hyphen
        ) {
            if (!has_alpha || has_digit || has_underscore || (end_offset - start_offset) < 2) {
                return;
            }

            string word = slice.substring (start_byte, end_byte - start_byte);
            if (is_word_valid (word)) {
                return;
            }

            // For hyphenated compounds (e.g. "well-known" or "Open-Source"), check each sub-word
            if (has_hyphen) {
                int sub_byte = 0;
                int sub_char = 0;
                int part_start_byte = 0;
                int part_start_char = 0;
                bool in_part = false;
                unichar c;

                int cb = 0;
                while (word.get_next_char (ref sub_byte, out c)) {
                    if (c == '-') {
                        if (in_part) {
                            string part = word.substring (part_start_byte, cb - part_start_byte);
                            if ((sub_char - part_start_char) >= 2 && !is_word_valid (part)) {
                                tag_offset_range (start_offset + part_start_char, start_offset + sub_char);
                            }
                            in_part = false;
                        }
                    } else if (!in_part) {
                        in_part = true;
                        part_start_byte = cb;
                        part_start_char = sub_char;
                    }
                    sub_char++;
                    cb = sub_byte;
                }

                if (in_part) {
                    string part = word.substring (part_start_byte, word.length - part_start_byte);
                    if ((sub_char - part_start_char) >= 2 && !is_word_valid (part)) {
                        tag_offset_range (start_offset + part_start_char, start_offset + sub_char);
                    }
                }
                return;
            }

            tag_offset_range (start_offset, end_offset);
        }

        private void tag_offset_range (int start_offset, int end_offset) {
            Gtk.TextIter s, e;
            buffer.get_iter_at_offset (out s, start_offset);
            buffer.get_iter_at_offset (out e, end_offset);
            buffer.apply_tag (misspelled_tag, s, e);
        }

        private bool is_word_valid (string word) {
            for (int i = 0; i < active_dicts.length; i++) {
                if (active_dicts[i].contains_word (word, word.length)) {
                    return true;
                }
            }
            if (word.contains ("’")) {
                string ascii_apos = word.replace ("’", "'");
                for (int i = 0; i < active_dicts.length; i++) {
                    if (active_dicts[i].contains_word (ascii_apos, ascii_apos.length)) {
                        return true;
                    }
                }
            }
            return false;
        }

        private void update_context_menu_at_iter (Gtk.TextIter iter) {
            corrections_section.remove_all ();
            current_misspelled_word = "";

            if (!_enabled || active_dicts.length == 0) {
                add_action.set_enabled (false);
                ignore_action.set_enabled (false);
                correct_action.set_enabled (false);
                return;
            }

            Gtk.TextIter probe = iter;
            if (!probe.has_tag (misspelled_tag)) {
                Gtk.TextIter prev = probe;
                if (prev.backward_char () && prev.has_tag (misspelled_tag)) {
                    probe = prev;
                } else {
                    add_action.set_enabled (false);
                    ignore_action.set_enabled (false);
                    correct_action.set_enabled (false);
                    return;
                }
            }

            Gtk.TextIter w_start = probe;
            if (!w_start.starts_tag (misspelled_tag)) {
                w_start.backward_to_tag_toggle (misspelled_tag);
            }
            Gtk.TextIter w_end = probe;
            if (!w_end.ends_tag (misspelled_tag)) {
                w_end.forward_to_tag_toggle (misspelled_tag);
            }

            string word = buffer.get_text (w_start, w_end, false);
            if (word.length == 0) {
                add_action.set_enabled (false);
                ignore_action.set_enabled (false);
                correct_action.set_enabled (false);
                return;
            }

            current_misspelled_word = word;
            if (target_start_mark == null) {
                target_start_mark = buffer.create_mark (null, w_start, true);
                target_end_mark = buffer.create_mark (null, w_end, false);
            } else {
                buffer.move_mark (target_start_mark, w_start);
                buffer.move_mark (target_end_mark, w_end);
            }

            add_action.set_enabled (true);
            ignore_action.set_enabled (true);
            correct_action.set_enabled (true);

            // Merge suggestions round-robin across all active dictionaries
            var per_dict = new GenericArray<GenericArray<string>> ();
            int max_len = 0;
            for (int i = 0; i < active_dicts.length; i++) {
                string[]? corr = active_dicts[i].list_corrections (word, word.length);
                var list = new GenericArray<string> ();
                if (corr != null) {
                    foreach (unowned string s in corr) {
                        if (s != null && s.length > 0) {
                            list.add (s);
                        }
                    }
                }
                if (list.length > max_len) {
                    max_len = list.length;
                }
                per_dict.add (list);
            }

            var merged = new GenericArray<string> ();
            var seen = new GenericSet<string> (str_hash, str_equal);
            for (int rank = 0; rank < max_len && merged.length < MAX_SUGGESTIONS; rank++) {
                for (int d = 0; d < per_dict.length && merged.length < MAX_SUGGESTIONS; d++) {
                    if (rank < per_dict[d].length) {
                        string candidate = per_dict[d][rank];
                        if (!seen.contains (candidate)) {
                            seen.add (candidate);
                            merged.add (candidate);
                        }
                    }
                }
            }

            for (int i = 0; i < merged.length; i++) {
                var item = new GLib.MenuItem (merged[i], null);
                item.set_action_and_target_value ("spelling.correct", new Variant.string (merged[i]));
                corrections_section.append_item (item);
            }
        }

        private static string[] to_strv (GenericArray<string> list) {
            string[] arr = new string[list.length];
            for (int i = 0; i < list.length; i++) {
                arr[i] = list[i];
            }
            return arr;
        }
    }
}
