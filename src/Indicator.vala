/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/**
 * Panel indicator for the coding agents: their usage limits, which one is the default, and the sessions started with
 * oculus-agent. Shown while AI is on and an agent is installed.
 */
public class Agents.Indicator : Wingpanel.Indicator {
    private Gtk.Image? icon = null;
    private PopoverWidget? popover_widget = null;
    private unowned Sessions sessions;
    private unowned Catalog catalog;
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
        catalog = Catalog.get_default ();
        var source = SettingsSchemaSource.get_default ();
        if (source != null && source.lookup ("com.oculusdesktop.ai", true) != null) {
            ai_settings = new GLib.Settings ("com.oculusdesktop.ai");
            ai_settings.changed["enabled"].connect (() => {
                catalog.set_enabled (ai_enabled ());
                update ();
            });
        }
        sessions.changed.connect (update);
        catalog.changed.connect (update);
        catalog.default_changed.connect (update);
        visible = false;
        catalog.set_enabled (ai_enabled ());
        update ();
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
        catalog.refresh_installed.begin ();
        catalog.refresh_usage.begin ();
    }

    public override void closed () {}

    private void update () {
        var count = sessions.list.length;
        // A running session means an agent is installed, even before the list has been read
        visible = ai_enabled () && (catalog.installed.length > 0 || count > 0);
        if (icon == null) return;

        var unattended = false;
        for (int i = 0; i < sessions.list.length; i++) unattended = unattended || sessions.list[i].unattended;
        if (unattended || catalog.nearly_used ()) {
            icon.add_css_class (Granite.CssClass.WARNING);
        } else {
            icon.remove_css_class (Granite.CssClass.WARNING);
        }

        string[] lines = {};
        var chosen = catalog.find (catalog.default_agent);
        if (chosen != null) lines += _("Default agent: %s").printf (chosen.name);
        if (count > 0) lines += ngettext ("%d coding agent running", "%d coding agents running", count).printf (count);
        icon.tooltip_text = lines.length > 0 ? string.joinv ("\n", lines) : _("Coding agents");
    }
}

public Wingpanel.Indicator? get_indicator (Module module, Wingpanel.ServerType server_type) {
    debug ("Activating Coding Agents Indicator");

    if (server_type != Wingpanel.ServerType.SESSION) {
        return null;
    }

    return new Agents.Indicator ();
}
