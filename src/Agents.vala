/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

public class Agents.Limit : Object {
    // "5h", "week", "month" or "other" (then `minutes` says how long, 0 when unknown)
    public string window;
    // The model or model group the window is for; empty for the plan's own
    public string name;
    public int minutes;
    // 0 to 1
    public double percent;
    // Unix time, 0 when not known
    public int64 resets_at;

    // Shown as a warning from here
    public const double NEARLY_USED = 0.9;
}

public class Agents.Agent : Object {
    public string id;
    public string name;
    public string plan = "";
    // As oculus-agent --usage says it; empty until it has been asked
    public string status = "";
    public bool stale;
    public int64 fetched_at;
    public GenericArray<Limit> limits = new GenericArray<Limit> ();
}

/**
 * The installed coding agents, how much of their usage limits each has used, and which one is the default. Both lists
 * come from oculus-agent; the default is its setting, the same one AI Settings changes.
 */
public class Agents.Catalog : Object {
    private const string SCHEMA = "com.oculusdesktop.agent";
    private const int INSTALLED_SECONDS = 5 * 60;
    private const int USAGE_SECONDS = 15 * 60;

    public GenericArray<Agent> installed { get; private set; default = new GenericArray<Agent> (); }
    public signal void changed ();
    public signal void default_changed ();

    private static Catalog? instance = null;
    private GLib.Settings? settings = null;
    private FileMonitor[] monitors = {};
    private uint installed_timer = 0;
    private uint usage_timer = 0;
    private uint soon = 0;
    private bool listing = false;
    private bool asking = false;
    private bool enabled = false;

    public static unowned Catalog get_default () {
        if (instance == null) {
            instance = new Catalog ();
        }
        return instance;
    }

    private Catalog () {
        var source = SettingsSchemaSource.get_default ();
        if (source != null && source.lookup (SCHEMA, true) != null) {
            settings = new GLib.Settings (SCHEMA);
            settings.changed["default-agent"].connect (() => default_changed ());
            // Read once, so that changes are signalled
            settings.get_string ("default-agent");
        }
    }

    public string default_agent {
        owned get { return settings != null ? settings.get_string ("default-agent") : ""; }
        set { if (settings != null && value != default_agent) settings.set_string ("default-agent", value); }
    }

    public Agent? find (string id) {
        for (int i = 0; i < installed.length; i++) {
            if (installed[i].id == id) return installed[i];
        }
        return null;
    }

    public bool nearly_used () {
        for (int i = 0; i < installed.length; i++) {
            for (int j = 0; j < installed[i].limits.length; j++) {
                if (installed[i].limits[j].percent >= Limit.NEARLY_USED) return true;
            }
        }
        return false;
    }

    // Nothing is looked at or asked while AI is off
    public void set_enabled (bool on) {
        if (on == enabled) return;
        enabled = on;
        if (on) {
            watch ();
            installed_timer = Timeout.add_seconds (INSTALLED_SECONDS, () => {
                refresh_installed.begin ();
                return Source.CONTINUE;
            });
            usage_timer = Timeout.add_seconds (USAGE_SECONDS, () => {
                refresh_usage.begin ();
                return Source.CONTINUE;
            });
            refresh_installed.begin ();
        } else {
            monitors = {};
            foreach (var id in new uint[] { installed_timer, usage_timer, soon }) {
                if (id != 0) Source.remove (id);
            }
            installed_timer = usage_timer = soon = 0;
            installed = new GenericArray<Agent> ();
            changed ();
        }
    }

    // Where installing an agent leaves a mark
    private void watch () {
        var home = Environment.get_home_dir ();
        var mise = Environment.get_variable ("MISE_DATA_DIR") ?? Path.build_filename (home, ".local", "share", "mise");
        foreach (var dir in new string[] { Path.build_filename (mise, "installs"), Path.build_filename (mise, "shims"), Path.build_filename (home, ".local", "bin") }) {
            try {
                var monitor = File.new_for_path (dir).monitor_directory (FileMonitorFlags.NONE);
                monitor.changed.connect (() => look_soon ());
                monitors += monitor;
            } catch (Error e) {
                debug ("Not watching %s: %s", dir, e.message);
            }
        }
    }

    // An install changes many files; look once it has been quiet for a moment
    private void look_soon () {
        if (soon != 0) Source.remove (soon);
        soon = Timeout.add_seconds (3, () => {
            soon = 0;
            refresh_installed.begin ();
            return Source.REMOVE;
        });
    }

    // The JSON array oculus-agent prints for one of its lists, or null when it could not be had
    private static async Json.Array? ask (string what) {
        try {
            var program = Environment.get_variable ("OCULUS_AGENT_PROGRAM") ?? "oculus-agent";
            var child = new Subprocess (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE, program, what, "--json");
            string? output = null;
            yield child.communicate_utf8_async (null, null, out output, null);
            if (!child.get_successful () || output == null) return null;
            var parser = new Json.Parser ();
            parser.load_from_data (output);
            var root = parser.get_root ();
            return root != null && root.get_node_type () == Json.NodeType.ARRAY ? root.get_array () : null;
        } catch (Error e) {
            debug ("Could not run oculus-agent %s: %s", what, e.message);
            return null;
        }
    }

    public async void refresh_installed () {
        if (!enabled || listing) return;
        listing = true;
        var list = yield ask ("--installed");
        listing = false;
        if (list == null || !enabled) return;

        var found = new GenericArray<Agent> ();
        var added = false;
        for (uint i = 0; i < list.get_length (); i++) {
            var o = list.get_object_element (i);
            var id = o.get_string_member ("id");
            var agent = find (id);
            if (agent == null) {
                agent = new Agent () { id = id, name = o.get_string_member ("name") };
                added = true;
            }
            found.add (agent);
        }
        if (!added && found.length == installed.length) return;
        installed = found;
        changed ();
        refresh_usage.begin ();
    }

    public async void refresh_usage () {
        if (!enabled || asking || installed.length == 0) return;
        asking = true;
        var list = yield ask ("--usage");
        asking = false;
        if (list == null || !enabled) return;

        for (uint i = 0; i < list.get_length (); i++) {
            var o = list.get_object_element (i);
            var agent = find (o.get_string_member ("id"));
            if (agent == null) continue;
            agent.plan = o.get_string_member ("plan");
            agent.status = o.get_string_member ("status");
            agent.stale = o.get_boolean_member ("stale");
            agent.fetched_at = o.get_int_member ("fetched_at");
            var limits = new GenericArray<Limit> ();
            var array = o.get_array_member ("limits");
            for (uint j = 0; j < array.get_length (); j++) {
                var l = array.get_object_element (j);
                limits.add (new Limit () {
                    window = l.get_string_member ("window"),
                    name = l.get_string_member ("name"),
                    minutes = (int) l.get_int_member ("minutes"),
                    percent = l.get_double_member ("percent"),
                    resets_at = l.get_int_member ("resets_at")
                });
            }
            agent.limits = limits;
        }
        changed ();
    }
}
