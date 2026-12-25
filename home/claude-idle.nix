{ pkgs, lib, ... }:

let
  # Holds an org.freedesktop.ScreenSaver inhibit (served by niri, respected by noctalia's idle
  # behaviors) while a Claude Code session is working. The inhibit lives as long as the D-Bus
  # connection, so if this script dies, idle goes back to normal.
  # Not wlinhibit: niri ignores Wayland inhibitors whose surface isn't visible.
  claudeIdleInhibit = pkgs.writers.writePython3Bin "claude-idle-inhibit" {
    libraries = [ pkgs.python3Packages.jeepney ];
    flakeIgnore = [ "E501" ];
  } ''
    import json
    import time
    from pathlib import Path

    from jeepney import DBusAddress, new_method_call
    from jeepney.io.blocking import open_dbus_connection
    from jeepney.wrappers import unwrap_msg

    SESSIONS = Path.home() / ".claude" / "sessions"
    SCREENSAVER = DBusAddress(
        "/org/freedesktop/ScreenSaver",
        bus_name="org.freedesktop.ScreenSaver",
        interface="org.freedesktop.ScreenSaver",
    )


    def is_busy(path):
        # Claude Code keeps one <pid>.json per session: "busy" during a turn, "idle" at the prompt.
        try:
            session = json.loads(path.read_text())
            if session["status"] != "busy":
                return False
            # A crashed session leaves its file behind: check that the pid is alive and not reused
            # (field 22 of /proc/<pid>/stat is the start time; the name before ")" may hold spaces).
            stat = Path(f"/proc/{session['pid']}/stat").read_text()
            return stat.rpartition(")")[2].split()[19] == str(session["procStart"])
        except (OSError, ValueError, KeyError):
            return False


    bus = open_dbus_connection(bus="SESSION")


    def call(method, signature, args):
        msg = new_method_call(SCREENSAVER, method, signature, args)
        return unwrap_msg(bus.send_and_get_reply(msg, timeout=10))


    cookie = None
    while True:
        busy = any(is_busy(p) for p in SESSIONS.glob("*.json"))
        if busy and cookie is None:
            cookie = call("Inhibit", "ss", ("Claude Code", "A session is working"))[0]
            print("inhibiting idle", flush=True)
        elif not busy and cookie is not None:
            call("UnInhibit", "u", (cookie,))
            cookie = None
            print("released", flush=True)
        time.sleep(10)
  '';
in
{
  systemd.user.services.claude-idle-inhibit = {
    Unit = {
      Description = "Keep the computer awake while a Claude Code session is working";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = lib.getExe claudeIdleInhibit;
      Restart = "always";
      RestartSec = 10;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
