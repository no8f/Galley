namespace Galley {

    public class TextStats {
        /**
         * Counts prose text words in [start, end), excluding Typst code, variables,
         * function calls, math blocks, raw blocks, labels, references, URLs, and comments.
         */
        public static int count_prose_words (
            GtkSource.Buffer buffer,
            Gtk.TextIter start,
            Gtk.TextIter end,
            out int prose_chars
        ) {
            prose_chars = 0;
            if (start.compare (end) >= 0) {
                return 0;
            }

            buffer.ensure_highlight (start, end);

            int words = 0;
            Gtk.TextIter cur = start;

            while (cur.compare (end) < 0) {
                if (buffer.iter_has_context_class (cur, "no-spell-check")) {
                    if (!buffer.iter_forward_to_context_class_toggle (ref cur, "no-spell-check")) {
                        break;
                    }
                    continue;
                }

                if (buffer.iter_has_context_class (cur, "comment")) {
                    if (!buffer.iter_forward_to_context_class_toggle (ref cur, "comment")) {
                        break;
                    }
                    continue;
                }

                Gtk.TextIter span_end = end;

                Gtk.TextIter next_code = cur;
                if (buffer.iter_forward_to_context_class_toggle (ref next_code, "no-spell-check")) {
                    if (next_code.compare (span_end) < 0) {
                        span_end = next_code;
                    }
                }

                Gtk.TextIter next_comment = cur;
                if (buffer.iter_forward_to_context_class_toggle (ref next_comment, "comment")) {
                    if (next_comment.compare (span_end) < 0) {
                        span_end = next_comment;
                    }
                }

                string slice = buffer.get_slice (cur, span_end, false);
                int span_chars = 0;
                words += count_words_in_prose_slice (slice, out span_chars);
                prose_chars += span_chars;

                cur = span_end;
            }

            return words;
        }

        private static int count_words_in_prose_slice (string slice, out int char_count) {
            int words = 0;
            int chars = 0;

            int idx = 0;
            unichar ch;
            bool in_word = false;
            bool word_has_alpha = false;

            while (slice.get_next_char (ref idx, out ch)) {
                if (ch != '\n' && ch != '\r') {
                    chars++;
                }

                bool is_word_core = ch.isalpha () || ch.ismark () || ch.isdigit ();
                bool is_inner_joiner = false;

                if (in_word && !is_word_core && (ch == '\'' || ch == 0x2019 || ch == '-')) {
                    int peek = idx;
                    unichar next_ch;
                    if (slice.get_next_char (ref peek, out next_ch) &&
                        (next_ch.isalpha () || next_ch.isdigit ())) {
                        is_inner_joiner = true;
                    }
                }

                if (is_word_core || is_inner_joiner) {
                    if (!in_word) {
                        in_word = true;
                        word_has_alpha = false;
                    }
                    if (ch.isalpha ()) {
                        word_has_alpha = true;
                    }
                } else if (in_word) {
                    if (word_has_alpha) {
                        words++;
                    }
                    in_word = false;
                }
            }

            if (in_word && word_has_alpha) {
                words++;
            }

            char_count = chars;
            return words;
        }
    }
}
