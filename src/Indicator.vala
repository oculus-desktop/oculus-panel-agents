/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/**
 * Panel indicator for coding agents started with oculus-agent. Shown while at least one runs, so it is clear when an
 * agent is working on the computer, above all one that runs without asking.
 */
public class Agents.Indicator : Wingpanel.Indicator {
    private Gtk.Image? icon = null;
    private PopoverWidget? popover_widget = null;
    private unowned Sessions sessions;
    private GLib.Settings? ai_settings = null;

    // AI off: the indicator is never shown. A missing schema counts as on.
    private bool ai_enabled () {
        return ai_settings == null || ai_settings.get_boolean ("enabled");
    }

    public Indicator () {
        GLib.Intl.bindtextdomain (GETTEXT_PACKAGE, LOCALEDIR);
        GLib.Intl.bind_textdomain_codeset (GETTEXT_PACKAGE, "UTF-8");

        Object (code_name: "agents");
    }

    construct {
        sessions = Sessions.get_default ();
        var source = SettingsSchemaSource.get_default ();
        if (source != null && source.lookup ("com.oculusdesktop.ai", true) != null) {
            ai_settings = new GLib.Settings ("com.oculusdesktop.ai");
            ai_settings.changed["enabled"].connect (update);
        }
        sessions.changed.connect (update);
        visible = ai_enabled () && sessions.list.length > 0;
    }

    public override Gtk.Widget get_display_widget () {
        if (icon == null) {
            icon = new Gtk.Image.from_icon_name ("oculus-agent-symbolic") {
                pixel_size = 24
            };
            update ();
        }
        return icon;
    }

    public override Gtk.Widget? get_widget () {
        if (popover_widget == null) {
            popover_widget = new PopoverWidget ();
            popover_widget.close_requested.connect (() => close ());
        }
        return popover_widget;
    }

    public override void opened () {
        sessions.reload ();
    }

    public override void closed () {}

    private void update () {
        var count = sessions.list.length;
        visible = ai_enabled () && count > 0;
        if (icon == null) return;

        var unattended = false;
        foreach (var s in sessions.list.data) unattended = unattended || s.unattended;
        if (unattended) icon.add_css_class (Granite.CssClass.WARNING); else icon.remove_css_class (Granite.CssClass.WARNING);
        icon.tooltip_text = ngettext ("%d coding agent running", "%d coding agents running", count).printf (count);
    }
}

public Wingpanel.Indicator? get_indicator (Module module, Wingpanel.ServerType server_type) {
    debug ("Activating Coding Agents Indicator");

    if (server_type != Wingpanel.ServerType.SESSION) {
        return null;
    }

    return new Agents.Indicator ();
}
