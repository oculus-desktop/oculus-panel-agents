# Wingpanel Coding Agents Indicator

Shows in the Oculus Desktop panel while a coding agent started with `oculus-agent` is running. It reads the
session records `oculus-agent` writes to `$XDG_RUNTIME_DIR/oculus-agent/`, lists each with its folder and whether it
runs without asking (and whether a snapshot was taken first), and has a Stop button that ends the session. A record
whose process is gone is removed.

    meson setup build && ninja -C build
