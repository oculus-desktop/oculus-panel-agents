/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

public class Agents.PopoverWidget : Gtk.Box {
    public signal void close_requested ();

    private Gtk.Box agents_box;
    private Gtk.Box sessions_box;
    private Gtk.Box sessions_section;
    private unowned Sessions sessions;
    private unowned Catalog catalog;
    private HashTable<string, Gtk.CheckButton> choices = new HashTable<string, Gtk.CheckButton> (str_hash, str_equal);
    private bool updating = false;

    class construct {
        // The toolkit draws a stub of the bar even for nothing used, which reads as something used
        var provider = new Gtk.CssProvider ();
        provider.load_from_string ("progressbar.agents-unused progress { opacity: 0; }");
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
    }

    construct {
        sessions = Sessions.get_default ();
        catalog = Catalog.get_default ();

        // The header label brings its own side padding in a popover
        var heading = new Granite.HeaderLabel (_("Default agent"));

        agents_box = new Gtk.Box (VERTICAL, 9) {
            margin_start = 12,
            margin_end = 12,
            margin_bottom = 6
        };
        var scrolled = new Gtk.ScrolledWindow () {
            hscrollbar_policy = NEVER,
            propagate_natural_height = true,
            max_content_height = 520,
            child = agents_box
        };

        sessions_box = new Gtk.Box (VERTICAL, 12) {
            margin_start = 12,
            margin_end = 12
        };
        sessions_section = new Gtk.Box (VERTICAL, 9);
        sessions_section.append (new Gtk.Separator (HORIZONTAL));
        sessions_section.append (sessions_box);

        var settings_button = new Wingpanel.PopoverMenuItem () {
            text = _("Agent Settings…")
        };
        settings_button.clicked.connect (() => {
            try {
                AppInfo.launch_default_for_uri ("settings://system/ai", null);
            } catch (Error e) {
                warning ("Could not open the AI settings: %s", e.message);
            }
            close_requested ();
        });

        orientation = VERTICAL;
        spacing = 9;
        margin_top = 6;
        width_request = 320;
        append (heading);
        append (scrolled);
        append (sessions_section);
        // The separator and the menu item as other indicators place them
        var last = new Gtk.Box (VERTICAL, 3);
        last.append (new Gtk.Separator (HORIZONTAL));
        last.append (settings_button);
        append (last);

        sessions.changed.connect (update_sessions);
        catalog.changed.connect (update_agents);
        catalog.default_changed.connect (update_choice);
        update_agents ();
        update_sessions ();
    }

    private static void clear (Gtk.Box box) {
        for (var child = box.get_first_child (); child != null; child = box.get_first_child ()) {
            box.remove (child);
        }
    }

    private void update_agents () {
        clear (agents_box);
        choices.remove_all ();
        Gtk.CheckButton? group = null;
        for (int i = 0; i < catalog.installed.length; i++) {
            var agent = catalog.installed[i];
            var choice = new Gtk.CheckButton () {
                valign = CENTER
            };
            choice.update_property (Gtk.AccessibleProperty.LABEL, agent.name, -1);
            if (group == null) {
                group = choice;
            } else {
                choice.group = group;
            }
            choices.insert (agent.id, choice);
            if (i > 0) agents_box.append (new Gtk.Separator (HORIZONTAL));
            agents_box.append (build_agent (agent, choice));
        }
        // A button alone in its group is a check box; a second, hidden one makes it a radio button
        if (catalog.installed.length == 1) {
            var other = new Gtk.CheckButton () { group = group, visible = false };
            agents_box.append (other);
        }
        update_choice ();
    }

    // The default may not be installed, and then none of them is chosen
    private void update_choice () {
        updating = true;
        var chosen = catalog.default_agent;
        foreach (unowned var id in choices.get_keys ()) choices[id].active = id == chosen;
        updating = false;
    }

    // The choice, the icon and the name share a line, so they are centred on each other; the limits go under the name
    private Gtk.Widget build_agent (Agent agent, Gtk.CheckButton choice) {
        var icon = new Gtk.Image.from_icon_name ("oculus-agent-" + agent.id) {
            pixel_size = 32
        };

        var name = new Gtk.Label (Markup.printf_escaped ("<b>%s</b>", agent.name)) {
            use_markup = true,
            halign = START,
            hexpand = true,
            xalign = 0
        };
        var title = new Gtk.Box (HORIZONTAL, 6) {
            hexpand = true
        };
        title.append (name);
        if (agent.plan != "") {
            var plan = small (agent.plan);
            plan.wrap = false;
            title.append (plan);
        }

        var details = new Gtk.Box (VERTICAL, 9);
        for (int i = 0; i < agent.limits.length; i++) {
            details.append (build_limit (agent.limits[i]));
        }
        if (agent.limits.length == 0) {
            title.orientation = VERTICAL;
            title.spacing = 0;
            title.valign = CENTER;
            title.append (small (status_text (agent.status)));
        } else if (agent.stale) {
            details.append (small (age_text (agent.fetched_at)));
        }

        var grid = new Gtk.Grid () {
            column_spacing = 9,
            row_spacing = 6
        };
        grid.attach (choice, 0, 0);
        grid.attach (icon, 1, 0);
        grid.attach (title, 2, 0);
        if (details.get_first_child () != null) grid.attach (details, 2, 1);

        // The icon and name choose the agent too, not only the small button
        foreach (var target in new Gtk.Widget[] { icon, title }) {
            var click = new Gtk.GestureClick ();
            click.released.connect (() => choice.active = true);
            target.add_controller (click);
        }
        choice.toggled.connect (() => {
            if (!updating && choice.active) catalog.default_agent = agent.id;
        });
        return grid;
    }

    private static Gtk.Widget build_limit (Limit limit) {
        var used = small (_("%s · %d%%").printf (window_text (limit), (int) Math.round (limit.percent * 100)));
        used.hexpand = true;
        var top = new Gtk.Box (HORIZONTAL, 6);
        top.append (used);
        if (limit.resets_at > 0) top.append (small (reset_text (limit.resets_at)));

        var bar = new Gtk.ProgressBar () {
            fraction = limit.percent
        };
        if (Math.round (limit.percent * 100) == 0) bar.add_css_class ("agents-unused");
        if (limit.percent >= Limit.NEARLY_USED) {
            used.remove_css_class (Granite.CssClass.DIM);
            used.add_css_class (Granite.CssClass.WARNING);
            bar.add_css_class (Granite.CssClass.WARNING);
        }

        var box = new Gtk.Box (VERTICAL, 3);
        box.append (top);
        box.append (bar);
        return box;
    }

    private static Gtk.Label small (string content) {
        var label = new Gtk.Label (content) {
            halign = START,
            xalign = 0,
            wrap = true,
            max_width_chars = 30
        };
        label.add_css_class (Granite.CssClass.SMALL);
        label.add_css_class (Granite.CssClass.DIM);
        return label;
    }

    private static string window_text (Limit limit) {
        string span;
        switch (limit.window) {
            case "5h": span = _("5 hours"); break;
            case "week": span = _("Week"); break;
            case "month": span = _("Month"); break;
            default:
                var hours = limit.minutes / 60;
                span = hours > 0 ? ngettext ("%d hour", "%d hours", hours).printf (hours) : _("Limit");
                break;
        }
        return limit.name == "" ? span : _("%s, %s").printf (limit.name, span);
    }

    private static string reset_text (int64 resets_at) {
        var left = resets_at - new DateTime.now_utc ().to_unix ();
        var minutes = (int) (int64.max (left, 0) / 60);
        if (minutes < 60) return _("resets in %d min").printf (minutes);
        if (minutes < 24 * 60) return _("resets in %d h %d min").printf (minutes / 60, minutes % 60);
        var when = new DateTime.from_unix_local (resets_at);
        // A weekday says enough within the week; further off, the date
        return _("resets %s").printf (when.format (minutes < 7 * 24 * 60 ? "%a" : "%-e %b"));
    }

    private static string age_text (int64 fetched_at) {
        var minutes = (int) (int64.max (new DateTime.now_utc ().to_unix () - fetched_at, 0) / 60);
        if (minutes < 60) return _("Updated %d min ago").printf (minutes);
        var hours = minutes / 60;
        return ngettext ("Updated %d hour ago", "Updated %d hours ago", hours).printf (hours);
    }

    private static string status_text (string status) {
        switch (status) {
            case "": return _("Checking usage…");
            case "signed-out": return _("Sign in to see usage limits");
            case "unsupported": return _("No usage limits to show");
            case "paused": return _("Limits are read again after it next runs");
            default: return _("Couldn’t read usage limits");
        }
    }

    private void update_sessions () {
        clear (sessions_box);
        for (int i = 0; i < sessions.list.length; i++) {
            sessions_box.append (build_session (sessions.list[i]));
        }
        sessions_section.visible = sessions.list.length > 0;
    }

    private Gtk.Widget build_session (Session s) {
        var name = new Gtk.Label (Markup.printf_escaped ("<b>%s</b>", s.name)) {
            use_markup = true,
            halign = START,
            xalign = 0
        };

        var detail = new Gtk.Label (Path.get_basename (s.cwd)) {
            halign = START,
            xalign = 0,
            ellipsize = MIDDLE,
            max_width_chars = 28,
            tooltip_text = s.cwd
        };
        detail.add_css_class (Granite.CssClass.DIM);

        var text = new Gtk.Box (VERTICAL, 2) {
            hexpand = true
        };
        text.append (name);
        text.append (detail);
        if (s.unattended) {
            var auto_label = new Gtk.Label (s.snapshot != "" ? _("Runs without asking. Snapshot taken first.") : _("Runs without asking. No snapshot.")) {
                halign = START,
                xalign = 0,
                wrap = true,
                max_width_chars = 28
            };
            auto_label.add_css_class (s.snapshot != "" ? Granite.CssClass.WARNING : Granite.CssClass.ERROR);
            text.append (auto_label);
        }

        var stop = new Gtk.Button.with_label (_("Stop")) {
            valign = CENTER
        };
        stop.add_css_class (Granite.CssClass.DESTRUCTIVE);
        stop.clicked.connect (() => Sessions.stop (s));

        var row = new Gtk.Box (HORIZONTAL, 12);
        row.append (text);
        row.append (stop);
        return row;
    }
}
