[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

delegate bool Condition ();

string home;

void wait_until (Condition condition) {
    var deadline = get_monotonic_time () + 15 * TimeSpan.SECOND;
    while (!condition ()) {
        assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, deadline);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (2000);
        }
    }
}

Gee.ArrayList<Gtk.Widget> find_all (Gtk.Widget root, Type type) {
    var found = new Gee.ArrayList<Gtk.Widget> ();
    if (root.get_type ().is_a (type)) {
        found.add (root);
    }

    for (var child = root.get_first_child (); child != null; child = child.get_next_sibling ()) {
        found.add_all (find_all (child, type));
    }

    return found;
}

Gtk.Label? label_with (Gtk.Widget root, string text) {
    foreach (var widget in find_all (root, typeof (Gtk.Label))) {
        var label = (Gtk.Label) widget;
        if (text in label.label) {
            return label;
        }
    }

    return null;
}

/* The radio button of the agent with this name */
Gtk.CheckButton choice_of (Gtk.Widget popover, string name) {
    foreach (var widget in find_all (popover, typeof (Gtk.Grid))) {
        if (label_with (widget, "<b>%s</b>".printf (name)) != null) {
            return (Gtk.CheckButton) ((Gtk.Grid) widget).get_child_at (0, 0);
        }
    }

    error ("no agent called %s", name);
}

void write_file (string name, string contents, int mode = 0600) {
    var path = Path.build_filename (home, name);
    DirUtils.create_with_parents (Path.get_dirname (path), 0700);
    try {
        FileUtils.set_contents (path, contents);
    } catch (Error e) {
        error (e.message);
    }

    FileUtils.chmod (path, mode);
}

string limit (string window, string name, int minutes, string percent, int64 resets_at) {
    return "{\"window\":\"%s\",\"name\":\"%s\",\"minutes\":%d,\"percent\":%s,\"resets_at\":%s}".printf (
        window, name, minutes, percent, resets_at.to_string ());
}

void write_session (string file, string name, int pid, bool unattended, string snapshot) {
    write_file ("run/oculus-agent/" + file,
        "{\"name\":\"%s\",\"pid\":%d,\"auto\":%s,\"snapshot\":\"%s\",\"cwd\":\"/srv/projects/%s-work\"}".printf (
            name, pid, unattended.to_string (), snapshot, name));
}

/* A process to stand for a running agent */
Subprocess running () {
    try {
        return new Subprocess (SubprocessFlags.NONE, "sleep", "60");
    } catch (Error e) {
        error (e.message);
    }
}

void write_usage () {
    var now = new DateTime.now_utc ().to_unix ();
    write_file ("usage.json", "[" +
        "{\"id\":\"codex\",\"plan\":\"Plus\",\"status\":\"ok\",\"stale\":true,\"fetched_at\":%s,\"limits\":[".printf (
            (now - 3 * 60 * 60 - 30).to_string ()) +
        limit ("5h", "", 300, "0.0", now + 30 * 60 + 30) + "," +
        limit ("week", "Big model", 10080, "0.95", now + 5 * 60 * 60 + 30) + "," +
        limit ("month", "", 43200, "0.5", now + 3 * 24 * 60 * 60) + "," +
        limit ("other", "", 120, "0.25", now + 30 * 24 * 60 * 60) + "," +
        limit ("other", "", 0, "0.1", 0) + "]}," +
        "{\"id\":\"claude\",\"plan\":\"\",\"status\":\"signed-out\",\"stale\":false,\"fetched_at\":0,\"limits\":[]}," +
        "{\"id\":\"nobody\",\"plan\":\"\",\"status\":\"ok\",\"stale\":false,\"fetched_at\":0,\"limits\":[]}]");
}

void test_sessions () {
    var sessions = Agents.Sessions.get_default ();
    assert_cmpuint (sessions.list.length, CompareOperator.EQ, 0);

    var first = running ();
    var second = running ();
    var gone = running ();
    var gone_pid = int.parse (gone.get_identifier ());
    gone.force_exit ();
    try {
        gone.wait ();
    } catch (Error e) {
        error (e.message);
    }

    write_session ("one.json", "Codex", int.parse (first.get_identifier ()), true, "snap");
    write_session ("two.json", "Claude", int.parse (second.get_identifier ()), false, "");
    write_session ("gone.json", "Gone", gone_pid, false, "");
    write_file ("run/oculus-agent/bad.json", "not json");
    write_file ("run/oculus-agent/notes.txt", "x");
    // The folder is watched
    wait_until (() => sessions.list.length == 2);
    assert_cmpint (sessions.list[0].pid, CompareOperator.LT, sessions.list[1].pid);
    wait_until (() => !FileUtils.test (Path.build_filename (home, "run/oculus-agent/gone.json"), FileTest.EXISTS));

    var popover = new Agents.PopoverWidget ();
    assert_nonnull (label_with (popover, "<b>Codex</b>"));
    assert_nonnull (label_with (popover, "Codex-work"));
    assert_nonnull (label_with (popover, "Runs without asking. Snapshot taken first."));
    assert_null (label_with (popover, "No snapshot."));

    var indicator = new Agents.Indicator ();
    var icon = (Gtk.Image) indicator.get_display_widget ();
    // Sessions alone are reason to be shown, and one running unattended is worth a warning
    assert_true (indicator.visible);
    assert_true (icon.has_css_class (Granite.CssClass.WARNING));
    assert_true ("2 coding agents running" in icon.tooltip_text);

    // Stop ends that session's process
    var row_stop = (Gtk.Button) null;
    foreach (var widget in find_all (popover, typeof (Gtk.Button))) {
        var button = (Gtk.Button) widget;
        if (button.label == "Stop" && label_with (button.parent, "<b>Claude</b>") != null) {
            row_stop = button;
        }
    }

    row_stop.clicked ();
    try {
        second.wait ();
    } catch (Error e) {
        error (e.message);
    }

    assert_true (second.get_if_signaled ());
    assert_cmpint (second.get_term_sig (), CompareOperator.EQ, Posix.Signal.TERM);

    first.force_exit ();
    try {
        first.wait ();
    } catch (Error e) {
        error (e.message);
    }

    sessions.reload ();
    assert_cmpuint (sessions.list.length, CompareOperator.EQ, 0);
}

/* With no agent listed (the program fails), running sessions are still shown */
void test_sessions_alone () {
    Environment.set_variable ("OCULUS_AGENT_PROGRAM", "false", true);
    test_sessions ();
}

void test_agents () {
    var settings = new Settings ("com.oculusdesktop.agent");
    var catalog = Agents.Catalog.get_default ();
    var indicator = new Agents.Indicator ();
    var icon = (Gtk.Image) indicator.get_display_widget ();
    var popover = (Agents.PopoverWidget) indicator.get_widget ();
    assert_true (popover == indicator.get_widget ());
    assert_true (icon == indicator.get_display_widget ());

    wait_until (() => catalog.installed.length == 1);
    wait_until (() => label_with (popover, "Sign in to see usage limits") == null &&
                      label_with (popover, "Week") != null);
    assert_true (indicator.visible);
    assert_nonnull (label_with (popover, "5 hours · 0%"));
    assert_nonnull (label_with (popover, "resets in 30 min"));
    assert_nonnull (label_with (popover, "Big model, Week · 95%"));
    assert_nonnull (label_with (popover, "resets in 5 h 0 min"));
    assert_nonnull (label_with (popover, "Month · 50%"));
    assert_nonnull (label_with (popover, "2 hours · 25%"));
    assert_nonnull (label_with (popover, "Limit · 10%"));
    assert_nonnull (label_with (popover, "Updated 3 hours ago"));
    assert_nonnull (label_with (popover, "Plus"));
    assert_true (label_with (popover, "95%").has_css_class (Granite.CssClass.WARNING));
    assert_false (label_with (popover, "50%").has_css_class (Granite.CssClass.WARNING));
    assert_true (catalog.nearly_used ());
    assert_true (icon.has_css_class (Granite.CssClass.WARNING));
    assert_cmpstr (icon.tooltip_text, CompareOperator.EQ, "Default agent: Codex");
    // The only agent is chosen, and its button is still a radio button
    assert_true (choice_of (popover, "Codex").active);
    var bars = find_all (popover, typeof (Gtk.ProgressBar));
    assert_true (bars[0].has_css_class ("agents-unused"));
    assert_cmpfloat (((Gtk.ProgressBar) bars[1]).fraction, CompareOperator.EQ, 0.95);

    // A second agent is installed: it is noticed by itself
    write_file ("installed.json", "[{\"id\":\"codex\",\"name\":\"Codex\"},{\"id\":\"claude\",\"name\":\"Claude\"}]");
    write_file (".local/bin/claude", "x");
    wait_until (() => catalog.installed.length == 2);
    wait_until (() => label_with (popover, "Sign in to see usage limits") != null);

    choice_of (popover, "Claude").active = true;
    assert_cmpstr (settings.get_string ("default-agent"), CompareOperator.EQ, "claude");
    assert_cmpstr (icon.tooltip_text, CompareOperator.EQ, "Default agent: Claude");
    settings.set_string ("default-agent", "codex");
    wait_until (() => choice_of (popover, "Codex").active);
    // One that is not installed leaves none chosen
    settings.set_string ("default-agent", "missing");
    wait_until (() => !choice_of (popover, "Codex").active && !choice_of (popover, "Claude").active);
    assert_cmpstr (icon.tooltip_text, CompareOperator.EQ, "Coding agents");

    string[,] statuses = {
        { "unsupported", "No usage limits to show" },
        { "paused", "Limits are read again after it next runs" },
        { "error", "Couldn’t read usage limits" },
        { "", "Checking usage…" }
    };
    for (int i = 0; i < statuses.length[0]; i++) {
        write_file ("usage.json", ("[{\"id\":\"claude\",\"plan\":\"\",\"status\":\"%s\",\"stale\":false," +
                                   "\"fetched_at\":0,\"limits\":[]}]").printf (statuses[i, 0]));
        indicator.opened ();
        wait_until (() => label_with (popover, statuses[i, 1]) != null);
    }

    // Turning AI off hides everything, and on reads it again
    var ai = new Settings ("com.oculusdesktop.ai");
    ai.set_boolean ("enabled", false);
    wait_until (() => !indicator.visible);
    assert_cmpuint (catalog.installed.length, CompareOperator.EQ, 0);
    assert_null (label_with (popover, "<b>Codex</b>"));
    ai.set_boolean ("enabled", true);
    wait_until (() => indicator.visible && catalog.installed.length == 2);
}

/*
 * One codex installed, its usage known, no sessions and the default settings. The indicator's session list and catalog
 * last as long as the process, so afterwards the catalog is switched off and reads everything again in the next case.
 */
class AgentsCase {
    private TestFunc body;

    public AgentsCase (owned TestFunc body) {
        this.body = (owned) body;
    }

    public void set_up (void* fixture) {
        write_file ("installed.json", "[{\"id\":\"codex\",\"name\":\"Codex\"}]");
        write_usage ();
        write_file ("agent", "#!/bin/sh\ncat \"$HOME/${1#--}.json\"\n", 0700);
        Environment.set_variable ("OCULUS_AGENT_PROGRAM", Path.build_filename (home, "agent"), true);
        new Settings ("com.oculusdesktop.agent").reset ("default-agent");
        new Settings ("com.oculusdesktop.ai").reset ("enabled");
    }

    public void run (void* fixture) {
        body ();
    }

    public void tear_down (void* fixture) {
        // Let a listing still running finish before the next case asks again
        var until = get_monotonic_time () + 500 * TimeSpan.MILLISECOND;
        wait_until (() => get_monotonic_time () > until);
        Agents.Catalog.get_default ().set_enabled (false);
        foreach (unowned var name in new string[] { "installed.json", "usage.json", "agent", ".local/bin/claude",
                                                   "run/oculus-agent/one.json", "run/oculus-agent/two.json",
                                                   "run/oculus-agent/bad.json", "run/oculus-agent/notes.txt" }) {
            FileUtils.unlink (Path.build_filename (home, name));
        }
        Agents.Sessions.get_default ().reload ();
    }
}

/* Kept for the whole process and only stopped: disposing of a TestDBus waits half a minute for the shared connections */
TestDBus test_bus;

/* A session bus of the test's own, and no system bus, as nothing here uses one. Up before GTK starts, as the bus's
 * watcher must not inherit its drivers; up () clears the display, which GTK needs. */
void start_bus () {
    string[] kept = { "DISPLAY", "WAYLAND_DISPLAY", "XDG_RUNTIME_DIR" };
    string?[] values = {};
    foreach (unowned var name in kept) {
        values += Environment.get_variable (name);
    }
    test_bus = new TestDBus (TestDBusFlags.NONE);
    test_bus.up ();
    for (var i = 0; i < kept.length; i++) {
        if (values[i] != null) {
            Environment.set_variable (kept[i], values[i], true);
        }
    }
    Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", "unix:path=/nonexistent", true);
}

/* Stopping the bus closes the shared connections, which must not end the process first */
void stop_bus () {
    try {
        Bus.get_sync (BusType.SESSION).exit_on_close = false;
    } catch (IOError e) {
        error (e.message);
    }
    test_bus.stop ();
}

int main (string[] args) {
    try {
        home = DirUtils.make_tmp ("agents-test-XXXXXX");
    } catch (Error e) {
        error (e.message);
    }

    // Nothing of the person's is read or written
    Environment.set_variable ("HOME", home, true);
    Environment.set_variable ("XDG_RUNTIME_DIR", Path.build_filename (home, "run"), true);
    Environment.set_variable ("MISE_DATA_DIR", Path.build_filename (home, "mise"), true);
    DirUtils.create_with_parents (Path.build_filename (home, ".local", "bin"), 0700);

    if (Environment.find_program_in_path ("dbus-daemon") == null) {
        return 77;
    }
    start_bus ();
    if (!Gtk.init_check ()) {
        stop_bus ();
        return 77;
    }
    /* Before criticals are fatal: with no portal on the bus, Granite logs one while it looks for the style */
    Granite.init ();
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);

    var suite = new TestSuite ("indicator");
    var sessions = new AgentsCase (test_sessions_alone);
    suite.add (new TestCase ("sessions", sessions.set_up, sessions.run, sessions.tear_down));
    var agents = new AgentsCase (test_agents);
    suite.add (new TestCase ("agents", agents.set_up, agents.run, agents.tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    var status = Test.run ();
    stop_bus ();
    Posix.system ("rm -rf '%s'".printf (home));
    return status;
}
