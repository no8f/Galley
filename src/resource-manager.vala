namespace Galley {

    public enum ResourceKind {
        IMAGE,
        BIBLIOGRAPHY
    }

    public class ResourceItem : Object {
        public ResourceKind kind { get; construct; }
        public File file { get; construct; }
        public string rel_path { get; construct; }
        public string display_name { get; construct; }
        public int64 size_bytes { get; construct; }
        public int citation_count { get; set; default = 0; }

        public ResourceItem (
            ResourceKind kind,
            File file,
            string rel_path,
            string display_name,
            int64 size_bytes
        ) {
            Object (
                kind: kind,
                file: file,
                rel_path: rel_path,
                display_name: display_name,
                size_bytes: size_bytes
            );
        }
    }

    public class CitationEntry : Object {
        public string key { get; construct; }
        public string entry_type { get; construct; }
        public string title { get; construct; }
        public string author { get; construct; }
        public string short_author { get; construct; }
        public string year { get; construct; }
        public string source_rel_path { get; construct; }

        public CitationEntry (
            string key,
            string entry_type,
            string title,
            string author,
            string short_author,
            string year,
            string source_rel_path
        ) {
            Object (
                key: key,
                entry_type: entry_type,
                title: title,
                author: author,
                short_author: short_author,
                year: year,
                source_rel_path: source_rel_path
            );
        }

        public string get_summary () {
            var sb = new StringBuilder ();
            if (short_author.length > 0) {
                sb.append (short_author);
            }
            if (year.length > 0) {
                if (sb.len > 0) {
                    sb.append (" (");
                    sb.append (year);
                    sb.append (")");
                } else {
                    sb.append (year);
                }
            }
            if (title.length > 0) {
                if (sb.len > 0) {
                    sb.append (" — ");
                }
                sb.append (title);
            }
            if (sb.len == 0) {
                sb.append (entry_type);
            }
            return sb.str;
        }

        public bool is_bare_typst_key () {
            if (key.length == 0) {
                return false;
            }
            int idx = 0;
            unichar ch;
            bool first = true;
            unichar last_ch = 0;
            while (key.get_next_char (ref idx, out ch)) {
                if (first) {
                    if (!(ch.isalnum () || ch == '_')) {
                        return false;
                    }
                    first = false;
                } else {
                    if (!(ch.isalnum () || ch == '_' || ch == '-' || ch == '.' || ch == ':')) {
                        return false;
                    }
                }
                last_ch = ch;
            }
            return last_ch != '.' && last_ch != ':';
        }

        public string get_typst_citation_expr () {
            if (is_bare_typst_key ()) {
                return "@%s".printf (key);
            }
            return "#cite(label(\"%s\"))".printf (escape_typst_string (key));
        }

        private static string escape_typst_string (string s) {
            return s.replace ("\\", "\\\\").replace ("\"", "\\\"");
        }
    }

    public class ResourceManager : Object {
        private const string[] IGNORED_DIRS = {
            "builddir", "build", "target", "node_modules", "__pycache__", "venv"
        };

        private string active_root_dir = "";
        private string? excluded_top_pdf = null;

        private GenericArray<ResourceItem> images = new GenericArray<ResourceItem> ();
        private GenericArray<ResourceItem> bibliographies = new GenericArray<ResourceItem> ();
        private GenericArray<CitationEntry> citations = new GenericArray<CitationEntry> ();

        private GenericArray<FileMonitor> monitors = new GenericArray<FileMonitor> ();
        private uint monitor_debounce_id = 0;

        public signal void changed ();

        public string root_directory {
            get { return active_root_dir; }
        }

        public ResourceManager (string initial_root_dir) {
            set_project_context (initial_root_dir, null);
        }

        public override void dispose () {
            clear_monitors ();
            if (monitor_debounce_id != 0) {
                Source.remove (monitor_debounce_id);
                monitor_debounce_id = 0;
            }
            base.dispose ();
        }

        public GenericArray<ResourceItem> get_images () {
            return images;
        }

        public GenericArray<ResourceItem> get_bibliographies () {
            return bibliographies;
        }

        public GenericArray<CitationEntry> get_citations () {
            return citations;
        }

        public void set_project_context (string root_dir, File? current_typ_file) {
            string? excluded = null;
            if (current_typ_file != null) {
                string? bname = current_typ_file.get_basename ();
                if (bname != null && bname.down ().has_suffix (".typ")) {
                    excluded = bname.substring (0, bname.length - 4) + ".pdf";
                }
            }

            if (active_root_dir == root_dir && excluded_top_pdf == excluded) {
                refresh ();
                return;
            }

            active_root_dir = root_dir;
            excluded_top_pdf = excluded;
            setup_monitors ();
            refresh ();
        }

        public void migrate_staged_to_directory (string staging_dir, string target_dir, File? saved_typ_file) {
            if (staging_dir.length > 0 && target_dir.length > 0 && staging_dir != target_dir) {
                copy_directory_contents_non_clobber (staging_dir, target_dir);
            }
            set_project_context (target_dir, saved_typ_file);
        }

        public void refresh () {
            images.remove_range (0, images.length);
            bibliographies.remove_range (0, bibliographies.length);
            citations.remove_range (0, citations.length);

            if (active_root_dir.length == 0 || !FileUtils.test (active_root_dir, FileTest.IS_DIR)) {
                changed ();
                return;
            }

            scan_directory (active_root_dir, "", 0);

            images.sort ((a, b) => a.rel_path.collate (b.rel_path));
            bibliographies.sort ((a, b) => a.rel_path.collate (b.rel_path));

            var seen_keys = new GenericSet<string> (str_hash, str_equal);
            for (int i = 0; i < bibliographies.length; i++) {
                var bib = bibliographies[i];
                var parsed = parse_bibliography_file (bib.file, bib.rel_path);
                bib.citation_count = parsed.length;
                for (int j = 0; j < parsed.length; j++) {
                    var entry = parsed[j];
                    if (!seen_keys.contains (entry.key)) {
                        seen_keys.add (entry.key);
                        citations.add (entry);
                    }
                }
            }

            changed ();
        }

        public async ResourceItem? import_image_async (File source_file) throws Error {
            return yield import_resource_internal_async (source_file, ResourceKind.IMAGE);
        }

        public async ResourceItem? import_bibliography_async (File source_file) throws Error {
            return yield import_resource_internal_async (source_file, ResourceKind.BIBLIOGRAPHY);
        }

        public bool remove_resource (ResourceItem item) throws Error {
            try {
                item.file.trash (null);
            } catch (Error trash_err) {
                item.file.delete (null);
            }
            refresh ();
            return true;
        }

        private async ResourceItem? import_resource_internal_async (
            File source_file,
            ResourceKind kind
        ) throws Error {
            if (active_root_dir.length == 0) {
                throw new IOError.FAILED ("No project workspace directory available.");
            }

            DirUtils.create_with_parents (active_root_dir, 0755);
            var root_file = File.new_for_path (active_root_dir);

            string? existing_rel = root_file.get_relative_path (source_file);
            File dest_file;
            string rel_path;

            if (existing_rel != null && !existing_rel.has_prefix ("..")) {
                dest_file = source_file;
                rel_path = normalize_slashes (existing_rel);
            } else {
                string basename = source_file.get_basename () ??
                    (kind == ResourceKind.IMAGE ? "image.png" : "references.bib");

                string dest_dir_path = (kind == ResourceKind.IMAGE)
                    ? Path.build_filename (active_root_dir, "assets")
                    : active_root_dir;
                DirUtils.create_with_parents (dest_dir_path, 0755);

                string target_path = resolve_destination_path (source_file, dest_dir_path, basename);
                dest_file = File.new_for_path (target_path);

                string? src_path = source_file.get_path ();
                if (src_path == null || src_path != target_path) {
                    yield source_file.copy_async (
                        dest_file,
                        FileCopyFlags.OVERWRITE,
                        Priority.DEFAULT,
                        null,
                        null
                    );
                }

                string? computed_rel = root_file.get_relative_path (dest_file);
                rel_path = normalize_slashes (computed_rel ?? basename);
            }

            setup_monitors ();
            refresh ();

            var list = (kind == ResourceKind.IMAGE) ? images : bibliographies;
            for (int i = 0; i < list.length; i++) {
                if (list[i].rel_path == rel_path) {
                    return list[i];
                }
            }

            int64 sz = query_file_size (dest_file);
            return new ResourceItem (kind, dest_file, rel_path, dest_file.get_basename () ?? rel_path, sz);
        }

        private static string resolve_destination_path (File src, string dest_dir, string basename) {
            string candidate = Path.build_filename (dest_dir, basename);
            if (!FileUtils.test (candidate, FileTest.EXISTS)) {
                return candidate;
            }

            // Reuse same filename if byte-identical to avoid duplicate copies
            string? src_path = src.get_path ();
            if (src_path != null && files_have_same_size (src_path, candidate)) {
                return candidate;
            }

            string stem = basename;
            string ext = "";
            int dot = basename.last_index_of_char ('.');
            if (dot > 0) {
                stem = basename.substring (0, dot);
                ext = basename.substring (dot);
            }

            for (int n = 1; n < 1000; n++) {
                string alt = Path.build_filename (dest_dir, "%s-%d%s".printf (stem, n, ext));
                if (!FileUtils.test (alt, FileTest.EXISTS)) {
                    return alt;
                }
            }

            return candidate;
        }

        private static bool files_have_same_size (string path_a, string path_b) {
            var fa = File.new_for_path (path_a);
            var fb = File.new_for_path (path_b);
            return query_file_size (fa) == query_file_size (fb);
        }

        private static int64 query_file_size (File f) {
            try {
                var info = f.query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
                return info.get_size ();
            } catch (Error e) {
                return 0;
            }
        }

        private static string normalize_slashes (string path) {
            return path.replace ("\\", "/");
        }

        private void setup_monitors () {
            clear_monitors ();
            if (active_root_dir.length == 0 || !FileUtils.test (active_root_dir, FileTest.IS_DIR)) {
                return;
            }

            watch_dir (active_root_dir);
            string assets_dir = Path.build_filename (active_root_dir, "assets");
            if (FileUtils.test (assets_dir, FileTest.IS_DIR)) {
                watch_dir (assets_dir);
            }
        }

        private void watch_dir (string path) {
            try {
                var mon = File.new_for_path (path).monitor_directory (FileMonitorFlags.NONE, null);
                mon.changed.connect ((f, other, ev) => {
                    schedule_monitor_refresh ();
                });
                monitors.add (mon);
            } catch (Error e) {
                // Non-fatal if OS file monitor limit is reached
            }
        }

        private void schedule_monitor_refresh () {
            if (monitor_debounce_id != 0) {
                Source.remove (monitor_debounce_id);
            }
            monitor_debounce_id = Timeout.add (250, () => {
                monitor_debounce_id = 0;
                refresh ();
                return Source.REMOVE;
            });
        }

        private void clear_monitors () {
            for (int i = 0; i < monitors.length; i++) {
                monitors[i].cancel ();
            }
            monitors.remove_range (0, monitors.length);
        }

        private void scan_directory (string dir_path, string rel_prefix, int depth) {
            try {
                var dir = Dir.open (dir_path, 0);
                string? name;
                while ((name = dir.read_name ()) != null) {
                    if (name.length == 0 || name.has_prefix (".")) {
                        continue;
                    }

                    string full_path = Path.build_filename (dir_path, name);
                    string rel_path = (rel_prefix.length > 0)
                        ? "%s/%s".printf (rel_prefix, name)
                        : name;

                    if (FileUtils.test (full_path, FileTest.IS_DIR)) {
                        if (depth < 1 && !is_ignored_dir (name)) {
                            scan_directory (full_path, rel_path, depth + 1);
                        }
                        continue;
                    }

                    if (!FileUtils.test (full_path, FileTest.IS_REGULAR)) {
                        continue;
                    }

                    string lower = name.down ();
                    if (is_image_filename (lower, depth)) {
                        if (depth == 0 && excluded_top_pdf != null && lower == excluded_top_pdf.down ()) {
                            continue;
                        }
                        var f = File.new_for_path (full_path);
                        images.add (new ResourceItem (
                            ResourceKind.IMAGE,
                            f,
                            rel_path,
                            name,
                            query_file_size (f)
                        ));
                    } else if (is_bibliography_filename (lower, full_path)) {
                        var f = File.new_for_path (full_path);
                        bibliographies.add (new ResourceItem (
                            ResourceKind.BIBLIOGRAPHY,
                            f,
                            rel_path,
                            name,
                            query_file_size (f)
                        ));
                    }
                }
            } catch (FileError e) {
                // Ignore unreadable directories
            }
        }

        private static bool is_ignored_dir (string name) {
            string lower = name.down ();
            foreach (unowned string ignored in IGNORED_DIRS) {
                if (lower == ignored) {
                    return true;
                }
            }
            return false;
        }

        private static bool is_image_filename (string lower_name, int depth) {
            if (lower_name.has_suffix (".png") ||
                lower_name.has_suffix (".jpg") ||
                lower_name.has_suffix (".jpeg") ||
                lower_name.has_suffix (".svg") ||
                lower_name.has_suffix (".gif") ||
                lower_name.has_suffix (".webp")) {
                return true;
            }
            // Include PDF vector figures placed in subdirectories (e.g. assets/plot.pdf)
            if (depth > 0 && lower_name.has_suffix (".pdf")) {
                return true;
            }
            return false;
        }

        private static bool is_bibliography_filename (string lower_name, string full_path) {
            if (lower_name.has_suffix (".bib")) {
                return true;
            }
            if (lower_name.has_suffix (".yml") || lower_name.has_suffix (".yaml")) {
                // Only treat YAML files as Hayagriva bibliographies if they look like citation files
                try {
                    string content;
                    if (FileUtils.get_contents (full_path, out content)) {
                        return content.contains ("type:") &&
                               (content.contains ("title:") || content.contains ("author:"));
                    }
                } catch (FileError e) {
                    return false;
                }
            }
            return false;
        }

        private static void copy_directory_contents_non_clobber (string src_dir, string dst_dir) {
            if (!FileUtils.test (src_dir, FileTest.IS_DIR)) {
                return;
            }
            DirUtils.create_with_parents (dst_dir, 0755);
            try {
                var dir = Dir.open (src_dir, 0);
                string? name;
                while ((name = dir.read_name ()) != null) {
                    if (name.has_prefix (".")) {
                        continue;
                    }
                    string s_full = Path.build_filename (src_dir, name);
                    string d_full = Path.build_filename (dst_dir, name);
                    if (FileUtils.test (s_full, FileTest.IS_DIR)) {
                        copy_directory_contents_non_clobber (s_full, d_full);
                    } else if (!FileUtils.test (d_full, FileTest.EXISTS)) {
                        try {
                            File.new_for_path (s_full).copy (
                                File.new_for_path (d_full),
                                FileCopyFlags.NONE,
                                null,
                                null
                            );
                        } catch (Error e) {
                            // Ignore individual copy error
                        }
                    }
                }
            } catch (FileError e) {
                // Ignore
            }
        }

        // --- BibTeX & Hayagriva Parsers ---

        private static GenericArray<CitationEntry> parse_bibliography_file (File file, string rel_path) {
            var entries = new GenericArray<CitationEntry> ();
            string? path = file.get_path ();
            if (path == null) {
                return entries;
            }

            string content;
            try {
                if (!FileUtils.get_contents (path, out content)) {
                    return entries;
                }
            } catch (FileError e) {
                return entries;
            }

            if (rel_path.down ().has_suffix (".bib")) {
                parse_bibtex (content, rel_path, entries);
            } else {
                parse_hayagriva_yaml (content, rel_path, entries);
            }

            return entries;
        }

        public static void parse_bibtex (
            string text,
            string source_rel_path,
            GenericArray<CitationEntry> out_entries
        ) {
            int len = text.length;
            int i = 0;

            while (i < len) {
                // Skip % line comments outside entries
                if (text[i] == '%') {
                    while (i < len && text[i] != '\n') {
                        i++;
                    }
                    continue;
                }

                if (text[i] != '@') {
                    i++;
                    continue;
                }

                i++; // past '@'
                while (i < len && text[i].isspace ()) {
                    i++;
                }

                int type_start = i;
                while (i < len && (text[i].isalnum () || text[i] == '_' || text[i] == '-')) {
                    i++;
                }
                if (i == type_start) {
                    continue;
                }

                string entry_type = text.substring (type_start, i - type_start).down ();

                while (i < len && text[i].isspace ()) {
                    i++;
                }
                if (i >= len || (text[i] != '{' && text[i] != '(')) {
                    continue;
                }

                char open_delim = text[i];
                char close_delim = (open_delim == '{') ? '}' : ')';
                i++; // past '{' or '('

                // Skip @comment, @preamble, @string blocks cleanly
                if (entry_type == "comment" || entry_type == "preamble" || entry_type == "string") {
                    int depth = 1;
                    while (i < len && depth > 0) {
                        if (text[i] == open_delim || text[i] == '{') {
                            depth++;
                        } else if (text[i] == close_delim || text[i] == '}') {
                            depth--;
                        }
                        i++;
                    }
                    continue;
                }

                while (i < len && text[i].isspace ()) {
                    i++;
                }

                int key_start = i;
                while (i < len && text[i] != ',' && text[i] != close_delim && !text[i].isspace ()) {
                    i++;
                }
                string key = text.substring (key_start, i - key_start).strip ();

                // Advance to comma after key
                while (i < len && text[i] != ',' && text[i] != close_delim) {
                    i++;
                }
                if (i < len && text[i] == ',') {
                    i++;
                }

                string title = "";
                string author = "";
                string editor = "";
                string year = "";
                string date = "";

                // Parse key = value fields inside the entry
                while (i < len) {
                    while (i < len && (text[i].isspace () || text[i] == ',')) {
                        i++;
                    }
                    if (i >= len) {
                        break;
                    }
                    if (text[i] == '%') {
                        while (i < len && text[i] != '\n') {
                            i++;
                        }
                        continue;
                    }
                    if (text[i] == close_delim) {
                        i++;
                        break;
                    }

                    int fname_start = i;
                    while (i < len && (text[i].isalnum () || text[i] == '_' || text[i] == '-')) {
                        i++;
                    }
                    if (i == fname_start) {
                        // Unexpected character — advance safely
                        i++;
                        continue;
                    }
                    string field_name = text.substring (fname_start, i - fname_start).down ();

                    while (i < len && text[i].isspace ()) {
                        i++;
                    }
                    if (i >= len || text[i] != '=') {
                        continue;
                    }
                    i++; // past '='

                    string val = read_bibtex_value (text, ref i, close_delim);
                    switch (field_name) {
                        case "title":
                            title = clean_latex_text (val);
                            break;
                        case "author":
                            author = clean_latex_text (val);
                            break;
                        case "editor":
                            editor = clean_latex_text (val);
                            break;
                        case "year":
                            year = extract_four_digit_year (val);
                            break;
                        case "date":
                            date = extract_four_digit_year (val);
                            break;
                        default:
                            break;
                    }
                }

                if (key.length > 0) {
                    string eff_author = (author.length > 0) ? author : editor;
                    string eff_year = (year.length > 0) ? year : date;
                    out_entries.add (new CitationEntry (
                        key,
                        entry_type,
                        title,
                        eff_author,
                        format_short_author (eff_author),
                        eff_year,
                        source_rel_path
                    ));
                }
            }
        }

        private static string read_bibtex_value (string text, ref int i, char entry_close) {
            int len = text.length;
            var sb = new StringBuilder ();

            while (i < len) {
                while (i < len && text[i].isspace ()) {
                    i++;
                }
                if (i >= len) {
                    break;
                }

                if (text[i] == '{') {
                    i++; // skip outer '{'
                    int start = i;
                    int depth = 1;
                    while (i < len && depth > 0) {
                        if (text[i] == '\\' && i + 1 < len) {
                            i += 2;
                            continue;
                        }
                        if (text[i] == '{') {
                            depth++;
                        } else if (text[i] == '}') {
                            depth--;
                            if (depth == 0) {
                                break;
                            }
                        }
                        i++;
                    }
                    sb.append (text.substring (start, i - start));
                    if (i < len && text[i] == '}') {
                        i++;
                    }
                } else if (text[i] == '"') {
                    i++; // skip opening '"'
                    int start = i;
                    int brace_depth = 0;
                    while (i < len) {
                        if (text[i] == '\\' && i + 1 < len) {
                            i += 2;
                            continue;
                        }
                        if (text[i] == '{') {
                            brace_depth++;
                        } else if (text[i] == '}' && brace_depth > 0) {
                            brace_depth--;
                        } else if (text[i] == '"' && brace_depth == 0) {
                            break;
                        }
                        i++;
                    }
                    sb.append (text.substring (start, i - start));
                    if (i < len && text[i] == '"') {
                        i++;
                    }
                } else {
                    int start = i;
                    while (i < len && text[i] != ',' && text[i] != '#' &&
                           text[i] != entry_close && !text[i].isspace ()) {
                        i++;
                    }
                    sb.append (text.substring (start, i - start));
                }

                while (i < len && text[i].isspace ()) {
                    i++;
                }
                // Handle BibTeX string concatenation operator `#`
                if (i < len && text[i] == '#') {
                    i++;
                    continue;
                }
                break;
            }

            return sb.str;
        }

        private static string clean_latex_text (string raw) {
            if (raw.length == 0) {
                return "";
            }
            string s = raw
                .replace ("\\&", "&")
                .replace ("\\%", "%")
                .replace ("\\_", "_")
                .replace ("---", "—")
                .replace ("--", "–")
                .replace ("~", " ");

            // Strip protective braces and collapse whitespace
            var sb = new StringBuilder ();
            bool prev_space = true;
            int idx = 0;
            unichar ch;
            while (s.get_next_char (ref idx, out ch)) {
                if (ch == '{' || ch == '}') {
                    continue;
                }
                if (ch.isspace ()) {
                    if (!prev_space) {
                        sb.append_c (' ');
                        prev_space = true;
                    }
                } else {
                    sb.append_unichar (ch);
                    prev_space = false;
                }
            }
            return sb.str.strip ();
        }

        private static string format_short_author (string author_field) {
            if (author_field.length == 0) {
                return "";
            }
            string[] authors = author_field.split (" and ");
            if (authors.length == 0) {
                return "";
            }

            string first = extract_surname (authors[0]);
            if (authors.length == 1) {
                return first;
            }
            if (authors.length == 2) {
                return "%s & %s".printf (first, extract_surname (authors[1]));
            }
            return "%s et al.".printf (first);
        }

        private static string extract_surname (string single_author) {
            string trimmed = single_author.strip ();
            int comma = trimmed.index_of_char (',');
            if (comma > 0) {
                return trimmed.substring (0, comma).strip ();
            }
            int space = trimmed.last_index_of_char (' ');
            if (space > 0 && space + 1 < trimmed.length) {
                return trimmed.substring (space + 1).strip ();
            }
            return trimmed;
        }

        private static string extract_four_digit_year (string raw) {
            string s = clean_latex_text (raw);
            for (int i = 0; i + 4 <= s.length; i++) {
                if (s[i].isdigit () && s[i + 1].isdigit () &&
                    s[i + 2].isdigit () && s[i + 3].isdigit ()) {
                    return s.substring (i, 4);
                }
            }
            return s;
        }

        public static void parse_hayagriva_yaml (
            string text,
            string source_rel_path,
            GenericArray<CitationEntry> out_entries
        ) {
            string cur_key = "";
            string cur_type = "";
            string cur_title = "";
            string cur_author = "";
            string cur_year = "";

            foreach (unowned string raw_line in text.split ("\n")) {
                if (raw_line.length == 0 || raw_line.strip ().has_prefix ("#")) {
                    continue;
                }

                // Top-level YAML mapping key (no leading indentation)
                if (!raw_line[0].isspace ()) {
                    int colon = raw_line.index_of_char (':');
                    if (colon > 0) {
                        if (cur_key.length > 0) {
                            out_entries.add (new CitationEntry (
                                cur_key,
                                cur_type,
                                cur_title,
                                cur_author,
                                format_short_author (cur_author),
                                cur_year,
                                source_rel_path
                            ));
                        }
                        cur_key = raw_line.substring (0, colon).strip ();
                        cur_type = "";
                        cur_title = "";
                        cur_author = "";
                        cur_year = "";
                    }
                } else if (cur_key.length > 0) {
                    string trimmed = raw_line.strip ();
                    int colon = trimmed.index_of_char (':');
                    if (colon > 0) {
                        string k = trimmed.substring (0, colon).strip ().down ();
                        string v = strip_yaml_quotes (trimmed.substring (colon + 1).strip ());
                        if (k == "type" && v.length > 0) {
                            cur_type = v;
                        } else if (k == "title" && v.length > 0) {
                            cur_title = v;
                        } else if (k == "author" && v.length > 0) {
                            cur_author = v;
                        } else if ((k == "date" || k == "year") && v.length > 0) {
                            cur_year = extract_four_digit_year (v);
                        }
                    }
                }
            }

            if (cur_key.length > 0) {
                out_entries.add (new CitationEntry (
                    cur_key,
                    cur_type,
                    cur_title,
                    cur_author,
                    format_short_author (cur_author),
                    cur_year,
                    source_rel_path
                ));
            }
        }

        private static string strip_yaml_quotes (string s) {
            if (s.length >= 2 &&
                ((s.has_prefix ("\"") && s.has_suffix ("\"")) ||
                 (s.has_prefix ("'") && s.has_suffix ("'")))) {
                return s.substring (1, s.length - 2);
            }
            return s;
        }
    }
}
