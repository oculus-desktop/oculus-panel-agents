/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

public class Agents.Session : Object {
    public string name;
    public int pid;
    public bool unattended;
    public string snapshot;
    public string cwd;
}

/**
 * The coding agent sessions that oculus-agent has recorded in $XDG_RUNTIME_DIR/oculus-agent. A record whose process is
 * gone (the launcher was killed before it could clean up) is ignored and removed.
 */
public class Agents.Sessions : Object {
    public GenericArray<Session> list { get; private set; default = new GenericArray<Session> (); }
    public signal void changed ();

    private static Sessions? instance = null;
    private FileMonitor? monitor = null;
    private string directory;

    public static unowned Sessions get_default () {
        if (instance == null) {
            instance = new Sessions ();
        }
        return instance;
    }

    private Sessions () {
        directory = Path.build_filename (Environment.get_variable ("XDG_RUNTIME_DIR") ?? Environment.get_tmp_dir (), "oculus-agent");
        DirUtils.create_with_parents (directory, 0700);
        try {
            monitor = File.new_for_path (directory).monitor_directory (FileMonitorFlags.NONE);
            monitor.changed.connect (() => reload ());
        } catch (Error e) {
            warning ("Could not watch %s: %s", directory, e.message);
        }
        reload ();
    }

    public void reload () {
        var found = new GenericArray<Session> ();
        try {
            var dir = Dir.open (directory);
            string? entry;
            while ((entry = dir.read_name ()) != null) {
                if (!entry.has_suffix (".json")) continue;
                var path = Path.build_filename (directory, entry);
                var session = read (path);
                if (session == null) continue;
                if (Posix.kill ((Posix.pid_t) session.pid, 0) != 0 && Posix.errno == Posix.ESRCH) {
                    FileUtils.unlink (path);
                    continue;
                }
                found.add (session);
            }
        } catch (Error e) {
            debug ("No sessions: %s", e.message);
        }
        found.sort ((a, b) => a.pid - b.pid);
        list = found;
        changed ();
    }

    private static Session? read (string path) {
        try {
            var parser = new Json.Parser ();
            parser.load_from_file (path);
            var o = parser.get_root ().get_object ();
            var s = new Session ();
            s.name = o.get_string_member ("name");
            s.pid = (int) o.get_int_member ("pid");
            s.unattended = o.get_boolean_member ("auto");
            s.snapshot = o.get_string_member ("snapshot");
            s.cwd = o.get_string_member ("cwd");
            return s;
        } catch (Error e) {
            return null;
        }
    }

    // Asks the session to end. The launcher passes the signal on by waiting for the agent, which gets it too.
    public static void stop (Session s) {
        Posix.kill ((Posix.pid_t) s.pid, Posix.Signal.TERM);
    }
}
