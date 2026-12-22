/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

public class Agents.PopoverWidget : Gtk.Box {
    public signal void close_requested ();

    private Gtk.Box list_box;
    private unowned Sessions sessions;

    construct {
        sessions = Sessions.get_default ();

        list_box = new Gtk.Box (VERTICAL, 12);

        var settings_button = new Gtk.Button.with_label (_("Agent Settings…")) {
            halign = START
        };
        settings_button.add_css_class (Granite.STYLE_CLASS_FLAT);
        settings_button.clicked.connect (() => {
            try {
                AppInfo.launch_default_for_uri ("settings://system/ai", null);
            } catch (Error e) {
                warning ("Could not open the AI settings: %s", e.message);
            }
            close_requested ();
        });

        orientation = VERTICAL;
        spacing = 6;
        margin_top = 12;
        margin_bottom = 6;
        margin_start = 12;
        margin_end = 12;
        width_request = 280;
        append (list_box);
        append (new Gtk.Separator (HORIZONTAL));
        append (settings_button);

        sessions.changed.connect (update);
        update ();
    }

    private void update () {
        for (var child = list_box.get_first_child (); child != null; child = list_box.get_first_child ()) {
            list_box.remove (child);
        }
        foreach (var s in sessions.list.data) {
            list_box.append (build_row (s));
        }
    }

    private Gtk.Widget build_row (Session s) {
        var name = new Gtk.Label (s.name) {
            halign = START,
            xalign = 0
        };
        name.add_css_class (Granite.STYLE_CLASS_H4_LABEL);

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
