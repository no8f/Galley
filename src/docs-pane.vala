namespace Galley {

    public class DocsPane : Gtk.Box {
        public const string HOME_URI = "https://typst.app/docs/";

        public Adw.HeaderBar header_bar { get; private set; }

        private Adw.WindowTitle pane_title;
        private Gtk.Button back_button;
        private Gtk.Button forward_button;
        private Gtk.Button home_button;
        private Gtk.Button reload_button;
        private Gtk.Button external_button;
        private Gtk.ProgressBar progress_bar;
        private Gtk.Stack stack;
        private Adw.StatusPage error_page;
        private WebKit.WebView? web_view = null;

        private string last_requested_uri = HOME_URI;

        construct {
            orientation = Gtk.Orientation.VERTICAL;
            hexpand = true;
            vexpand = true;
            width_request = 280;
            add_css_class ("docs-pane");

            setup_section_actions ();

            var toolbar_view = new Adw.ToolbarView ();
            toolbar_view.hexpand = true;
            toolbar_view.vexpand = true;

            // Left split header bar
            header_bar = new Adw.HeaderBar ();
            header_bar.show_start_title_buttons = true;
            header_bar.show_end_title_buttons = false;

            pane_title = new Adw.WindowTitle ("Documentation", "typst.app/docs");
            header_bar.title_widget = pane_title;

            // Start: Back / Forward + Home
            var nav_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            nav_box.add_css_class ("linked");

            back_button = new Gtk.Button.from_icon_name ("go-previous-symbolic");
            back_button.tooltip_text = "Back (Alt+Left)";
            back_button.sensitive = false;
            back_button.clicked.connect (() => {
                if (web_view != null && web_view.can_go_back ()) {
                    web_view.go_back ();
                }
            });

            forward_button = new Gtk.Button.from_icon_name ("go-next-symbolic");
            forward_button.tooltip_text = "Forward (Alt+Right)";
            forward_button.sensitive = false;
            forward_button.clicked.connect (() => {
                if (web_view != null && web_view.can_go_forward ()) {
                    web_view.go_forward ();
                }
            });

            nav_box.append (back_button);
            nav_box.append (forward_button);
            header_bar.pack_start (nav_box);

            home_button = new Gtk.Button.from_icon_name ("go-home-symbolic");
            home_button.tooltip_text = "Documentation Home";
            home_button.clicked.connect (() => {
                navigate_to (HOME_URI);
            });
            header_bar.pack_start (home_button);

            // End: Open in browser, Reload, Section quick-jump menu
            external_button = new Gtk.Button.from_icon_name ("web-browser-symbolic");
            external_button.tooltip_text = "Open in Browser";
            external_button.clicked.connect (open_current_in_browser);
            header_bar.pack_end (external_button);

            reload_button = new Gtk.Button.from_icon_name ("view-refresh-symbolic");
            reload_button.tooltip_text = "Reload Documentation";
            reload_button.clicked.connect (() => {
                ensure_loaded ();
                if (web_view != null) {
                    if (web_view.is_loading) {
                        web_view.stop_loading ();
                    } else if (stack.visible_child_name == "error") {
                        web_view.load_uri (last_requested_uri);
                    } else {
                        web_view.reload ();
                    }
                }
            });
            header_bar.pack_end (reload_button);

            var sections_menu = new GLib.Menu ();
            var core_section = new GLib.Menu ();
            core_section.append ("Overview", "docs.open-section('overview')");
            core_section.append ("Tutorial", "docs.open-section('tutorial')");
            core_section.append ("Reference", "docs.open-section('reference')");
            core_section.append ("Guides", "docs.open-section('guides')");
            sections_menu.append_section (null, core_section);

            var ref_section = new GLib.Menu ();
            ref_section.append ("Syntax", "docs.open-section('syntax')");
            ref_section.append ("Styling", "docs.open-section('styling')");
            ref_section.append ("Scripting", "docs.open-section('scripting')");
            ref_section.append ("Math", "docs.open-section('math')");
            ref_section.append ("Symbols", "docs.open-section('symbols')");
            sections_menu.append_section ("Reference Topics", ref_section);

            var pkg_section = new GLib.Menu ();
            pkg_section.append ("Typst Universe (Packages)", "docs.open-section('universe')");
            sections_menu.append_section (null, pkg_section);

            var sections_button = new Gtk.MenuButton ();
            sections_button.icon_name = "view-list-symbolic";
            sections_button.menu_model = sections_menu;
            sections_button.tooltip_text = "Jump to Section";
            header_bar.pack_end (sections_button);

            toolbar_view.add_top_bar (header_bar);

            // Content stack + top OSD loading progress bar
            stack = new Gtk.Stack ();
            stack.transition_type = Gtk.StackTransitionType.CROSSFADE;
            stack.hexpand = true;
            stack.vexpand = true;

            var placeholder = new Adw.StatusPage ();
            placeholder.icon_name = "accessories-dictionary-symbolic";
            placeholder.title = "Typst Documentation";
            placeholder.description = "Loading official Typst documentation…";
            stack.add_named (placeholder, "placeholder");

            error_page = new Adw.StatusPage ();
            error_page.icon_name = "network-offline-symbolic";
            error_page.title = "Could Not Load Documentation";
            error_page.description = "Check your internet connection to browse typst.app/docs.";

            var retry_button = new Gtk.Button.with_label ("Retry");
            retry_button.halign = Gtk.Align.CENTER;
            retry_button.add_css_class ("pill");
            retry_button.add_css_class ("suggested-action");
            retry_button.clicked.connect (() => {
                navigate_to (last_requested_uri);
            });
            error_page.child = retry_button;
            stack.add_named (error_page, "error");

            stack.visible_child_name = "placeholder";

            var overlay = new Gtk.Overlay ();
            overlay.hexpand = true;
            overlay.vexpand = true;
            overlay.child = stack;

            progress_bar = new Gtk.ProgressBar ();
            progress_bar.valign = Gtk.Align.START;
            progress_bar.hexpand = true;
            progress_bar.visible = false;
            progress_bar.add_css_class ("osd");
            overlay.add_overlay (progress_bar);

            toolbar_view.content = overlay;
            append (toolbar_view);

            Adw.StyleManager.get_default ().notify["dark"].connect (() => {
                sync_webview_background ();
            });
        }

        private void setup_section_actions () {
            var group = new SimpleActionGroup ();
            var open_action = new SimpleAction ("open-section", VariantType.STRING);
            open_action.activate.connect ((param) => {
                if (param == null) {
                    return;
                }
                switch (param.get_string ()) {
                    case "tutorial":
                        navigate_to ("https://typst.app/docs/tutorial/");
                        break;
                    case "reference":
                        navigate_to ("https://typst.app/docs/reference/");
                        break;
                    case "guides":
                        navigate_to ("https://typst.app/docs/guides/");
                        break;
                    case "syntax":
                        navigate_to ("https://typst.app/docs/reference/syntax/");
                        break;
                    case "styling":
                        navigate_to ("https://typst.app/docs/reference/styling/");
                        break;
                    case "scripting":
                        navigate_to ("https://typst.app/docs/reference/scripting/");
                        break;
                    case "math":
                        navigate_to ("https://typst.app/docs/reference/math/");
                        break;
                    case "symbols":
                        navigate_to ("https://typst.app/docs/reference/symbols/sym/");
                        break;
                    case "universe":
                        navigate_to ("https://typst.app/universe/");
                        break;
                    default:
                        navigate_to (HOME_URI);
                        break;
                }
            });
            group.add_action (open_action);
            insert_action_group ("docs", group);
        }

        public void ensure_loaded () {
            if (web_view != null) {
                return;
            }

            var wk_settings = new WebKit.Settings ();
            wk_settings.enable_smooth_scrolling = true;
            wk_settings.enable_back_forward_navigation_gestures = true;
            wk_settings.enable_developer_extras = false;

            web_view = new WebKit.WebView ();
            web_view.set_settings (wk_settings);
            web_view.hexpand = true;
            web_view.vexpand = true;
            sync_webview_background ();

            web_view.get_back_forward_list ().changed.connect (() => {
                update_navigation_state ();
            });

            web_view.notify["uri"].connect (() => {
                unowned string current = web_view.uri;
                if (current != null && current.has_prefix ("http")) {
                    last_requested_uri = current;
                }
                update_navigation_state ();
            });

            web_view.notify["title"].connect (() => {
                update_header_subtitle ();
            });

            web_view.notify["is-loading"].connect (() => {
                bool loading = web_view.is_loading;
                progress_bar.visible = loading;
                reload_button.icon_name = loading
                    ? "process-stop-symbolic"
                    : "view-refresh-symbolic";
                reload_button.tooltip_text = loading
                    ? "Stop Loading"
                    : "Reload Documentation";
                update_navigation_state ();
            });

            web_view.notify["estimated-load-progress"].connect (() => {
                progress_bar.fraction = web_view.estimated_load_progress.clamp (0.0, 1.0);
            });

            web_view.load_changed.connect ((load_event) => {
                if (load_event == WebKit.LoadEvent.COMMITTED) {
                    stack.visible_child_name = "web";
                }
                update_navigation_state ();
                update_header_subtitle ();
            });

            web_view.load_failed.connect ((load_event, failing_uri, err) => {
                if (err is WebKit.NetworkError.CANCELLED ||
                    err is WebKit.PolicyError.FRAME_LOAD_INTERRUPTED_BY_POLICY_CHANGE) {
                    return false;
                }
                last_requested_uri = failing_uri;
                error_page.description = err.message;
                stack.visible_child_name = "error";
                return true;
            });

            web_view.decide_policy.connect ((decision, type) => {
                if (type == WebKit.PolicyDecisionType.NAVIGATION_ACTION ||
                    type == WebKit.PolicyDecisionType.NEW_WINDOW_ACTION) {
                    var nav_decision = decision as WebKit.NavigationPolicyDecision;
                    if (nav_decision != null) {
                        unowned var action = nav_decision.get_navigation_action ();
                        unowned var req = action.get_request ();
                        unowned string target_uri = req.get_uri ();

                        if (type == WebKit.PolicyDecisionType.NEW_WINDOW_ACTION) {
                            launch_external_uri (target_uri);
                            decision.ignore ();
                            return true;
                        }

                        if (action.is_user_gesture () &&
                            target_uri != null &&
                            (target_uri.has_prefix ("http://") || target_uri.has_prefix ("https://")) &&
                            !is_typst_docs_domain (target_uri)) {
                            launch_external_uri (target_uri);
                            decision.ignore ();
                            return true;
                        }
                    }
                }
                return false;
            });

            // Support Alt+Left / Alt+Right history navigation inside the WebView
            var key_ctrl = new Gtk.EventControllerKey ();
            key_ctrl.key_pressed.connect ((keyval, keycode, state) => {
                if ((state & Gdk.ModifierType.ALT_MASK) != 0) {
                    if (keyval == Gdk.Key.Left && web_view != null && web_view.can_go_back ()) {
                        web_view.go_back ();
                        return true;
                    }
                    if (keyval == Gdk.Key.Right && web_view != null && web_view.can_go_forward ()) {
                        web_view.go_forward ();
                        return true;
                    }
                }
                return false;
            });
            web_view.add_controller (key_ctrl);

            stack.add_named (web_view, "web");
            stack.visible_child_name = "web";
            web_view.load_uri (last_requested_uri);
        }

        public void navigate_to (string uri) {
            last_requested_uri = uri;
            ensure_loaded ();
            if (web_view != null) {
                stack.visible_child_name = "web";
                web_view.load_uri (uri);
            }
        }

        private bool is_typst_docs_domain (string uri) {
            return uri.has_prefix ("https://typst.app/") ||
                   uri.has_prefix ("http://typst.app/");
        }

        private void update_navigation_state () {
            if (web_view == null) {
                back_button.sensitive = false;
                forward_button.sensitive = false;
                return;
            }
            back_button.sensitive = web_view.can_go_back ();
            forward_button.sensitive = web_view.can_go_forward ();
        }

        private void update_header_subtitle () {
            if (web_view == null) {
                pane_title.subtitle = "typst.app/docs";
                return;
            }
            unowned string page_title = web_view.title;
            if (page_title != null && page_title.strip ().length > 0) {
                string clean = page_title.replace (" – Typst Documentation", "")
                                         .replace (" - Typst Documentation", "")
                                         .strip ();
                pane_title.subtitle = clean.length > 0 ? clean : "typst.app/docs";
            } else {
                pane_title.subtitle = "typst.app/docs";
            }
        }

        private void sync_webview_background () {
            if (web_view == null) {
                return;
            }
            bool dark = Adw.StyleManager.get_default ().dark;
            Gdk.RGBA bg = {};
            if (dark) {
                bg.parse ("#1e1e1e");
            } else {
                bg.parse ("#ffffff");
            }
            web_view.set_background_color (bg);
        }

        private void open_current_in_browser () {
            string uri = HOME_URI;
            if (web_view != null && web_view.uri != null && web_view.uri.has_prefix ("http")) {
                uri = web_view.uri;
            } else if (last_requested_uri.has_prefix ("http")) {
                uri = last_requested_uri;
            }
            launch_external_uri (uri);
        }

        private void launch_external_uri (string? uri) {
            if (uri == null || uri.length == 0) {
                return;
            }
            var root_win = get_root () as Gtk.Window;
            var launcher = new Gtk.UriLauncher (uri);
            launcher.launch.begin (root_win, null);
        }
    }
}
