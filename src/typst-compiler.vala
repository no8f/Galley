namespace Galley {

    public class TypstDiagnostic : Object {
        public int line { get; construct; }
        public int column { get; construct; }
        public bool is_error { get; construct; }
        public string message { get; construct; }

        public TypstDiagnostic (int line, int column, bool is_error, string message) {
            Object (
                line: line,
                column: column,
                is_error: is_error,
                message: message
            );
        }
    }

    public class CompileResult : Object {
        public bool success { get; construct; }
        public string? pdf_path { get; construct; }
        public GenericArray<TypstDiagnostic> diagnostics { get; construct; }
        public string raw_stderr { get; construct; }

        public CompileResult (
            bool success,
            string? pdf_path,
            GenericArray<TypstDiagnostic> diagnostics,
            string raw_stderr
        ) {
            Object (
                success: success,
                pdf_path: pdf_path,
                diagnostics: diagnostics,
                raw_stderr: raw_stderr
            );
        }
    }

    public class TypstCompiler : Object {
        private string temp_dir;
        private string workspace_dir;
        private int buffer_slot = 0;
        private Regex? diag_regex = null;

        public TypstCompiler () {
            try {
                temp_dir = DirUtils.make_tmp ("galley-XXXXXX");
            } catch (FileError e) {
                warning ("Failed to create temporary directory: %s", e.message);
                temp_dir = Environment.get_tmp_dir ();
            }

            workspace_dir = Path.build_filename (temp_dir, "workspace");
            DirUtils.create_with_parents (workspace_dir, 0700);

            try {
                diag_regex = new Regex (
                    "^[^:]+:(\\d+):(\\d+):\\s*(error|warning):\\s*(.+)$",
                    RegexCompileFlags.OPTIMIZE
                );
            } catch (RegexError e) {
                warning ("Failed to compile diagnostic regex: %s", e.message);
            }
        }

        public override void dispose () {
            cleanup ();
            base.dispose ();
        }

        public string get_staging_dir () {
            return workspace_dir;
        }

        public static bool is_available () {
            return Environment.find_program_in_path ("typst") != null;
        }

        public async CompileResult compile_async (
            string source,
            string? root_dir,
            Cancellable? cancellable = null
        ) throws Error {
            buffer_slot = 1 - buffer_slot;
            string out_path = Path.build_filename (temp_dir, "preview-%d.pdf".printf (buffer_slot));

            return yield run_typst_async (source, root_dir, out_path, cancellable);
        }

        public async CompileResult export_pdf_async (
            string source,
            string? root_dir,
            File destination,
            Cancellable? cancellable = null
        ) throws Error {
            string? dest_path = destination.get_path ();
            if (dest_path == null) {
                throw new IOError.NOT_SUPPORTED ("Only local file destinations are supported for PDF export.");
            }
            return yield run_typst_async (source, root_dir, dest_path, cancellable);
        }

        private async CompileResult run_typst_async (
            string source,
            string? root_dir,
            string output_path,
            Cancellable? cancellable
        ) throws Error {
            string effective_root = (root_dir != null && root_dir.length > 0)
                ? root_dir
                : workspace_dir;

            var argv = new GenericArray<string> ();
            argv.add ("typst");
            argv.add ("compile");
            argv.add ("--diagnostic-format");
            argv.add ("short");

            if (effective_root.length > 0) {
                argv.add ("--root");
                argv.add (effective_root);
            }

            argv.add ("-");
            argv.add (output_path);

            string[] args = new string[argv.length];
            for (int i = 0; i < argv.length; i++) {
                args[i] = argv[i];
            }

            var launcher = new SubprocessLauncher (
                SubprocessFlags.STDIN_PIPE |
                SubprocessFlags.STDOUT_PIPE |
                SubprocessFlags.STDERR_PIPE
            );

            if (effective_root.length > 0) {
                launcher.set_cwd (effective_root);
            }

            Subprocess proc = launcher.spawnv (args);

            ulong cancel_id = 0;
            if (cancellable != null) {
                cancel_id = cancellable.connect (() => {
                    proc.force_exit ();
                });
            }

            string? stdout_buf = null;
            string? stderr_buf = null;

            try {
                yield proc.communicate_utf8_async (source, cancellable, out stdout_buf, out stderr_buf);
            } finally {
                if (cancellable != null && cancel_id != 0) {
                    cancellable.disconnect (cancel_id);
                }
            }

            if (cancellable != null && cancellable.is_cancelled ()) {
                throw new IOError.CANCELLED ("Compilation cancelled");
            }

            string stderr_text = stderr_buf ?? "";
            var diagnostics = parse_diagnostics (stderr_text);
            bool ok = proc.get_successful () && FileUtils.test (output_path, FileTest.EXISTS);

            if (!ok && diagnostics.length == 0 && stderr_text.strip ().length > 0) {
                diagnostics.add (new TypstDiagnostic (1, 1, true, stderr_text.strip ()));
            }

            return new CompileResult (ok, ok ? output_path : null, diagnostics, stderr_text);
        }

        private GenericArray<TypstDiagnostic> parse_diagnostics (string stderr_text) {
            var list = new GenericArray<TypstDiagnostic> ();
            if (stderr_text.length == 0) {
                return list;
            }

            foreach (unowned string raw_line in stderr_text.split ("\n")) {
                string line = raw_line.strip ();
                if (line.length == 0) {
                    continue;
                }

                if (diag_regex != null) {
                    MatchInfo info;
                    if (diag_regex.match (line, 0, out info)) {
                        int line_num = int.parse (info.fetch (1));
                        int col_num = int.parse (info.fetch (2));
                        bool is_err = info.fetch (3) == "error";
                        string msg = info.fetch (4).strip ();
                        list.add (new TypstDiagnostic (line_num, col_num, is_err, msg));
                    }
                }
            }

            return list;
        }

        public void cleanup () {
            if (temp_dir.length == 0 || temp_dir == Environment.get_tmp_dir ()) {
                return;
            }
            for (int i = 0; i < 2; i++) {
                string path = Path.build_filename (temp_dir, "preview-%d.pdf".printf (i));
                FileUtils.unlink (path);
            }
            remove_tree (workspace_dir);
            DirUtils.remove (temp_dir);
            temp_dir = "";
        }

        private static void remove_tree (string dir_path) {
            if (!FileUtils.test (dir_path, FileTest.IS_DIR)) {
                return;
            }
            try {
                var dir = Dir.open (dir_path, 0);
                string? name;
                while ((name = dir.read_name ()) != null) {
                    string full = Path.build_filename (dir_path, name);
                    if (FileUtils.test (full, FileTest.IS_DIR) &&
                        !FileUtils.test (full, FileTest.IS_SYMLINK)) {
                        remove_tree (full);
                    } else {
                        FileUtils.unlink (full);
                    }
                }
            } catch (FileError e) {
                // Ignore cleanup errors
            }
            DirUtils.remove (dir_path);
        }
    }
}
