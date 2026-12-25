{ pkgs, inputs, ... }:

{
  dconf.settings = {
    "org/gnome/desktop/interface" = {
      color-scheme = "prefer-dark";
      icon-theme = "Papirus-Dark";
    };
  };

  programs.noctalia = {
    enable = true;
    systemd.enable = true;
    # Launched apps get their own systemd unit instead of living in noctalia.service's cgroup,
    # so oomd kills one app, not the shell together with the browser.
    settings.shell.launch_apps_as_systemd_services = true;
    # Push wallpaper/palette/monitor layout to noctalia-greeter on every change
    # (passwordless via services.displayManager.noctalia-greeter.passwordlessSyncUsers).
    settings.shell.greeter_sync.auto_sync = true;
    settings.shell.screenshot = {
      directory = "~/Pictures/Screenshots";
      freeze_screen = true;
      copy_to_clipboard = true;
      save_to_file = true;
      # No annotate by default: it would open the editor on every Print. Ctrl+Print annotates.
    };
    # Native idle (respects Wayland/ScreenSaver idle inhibitors, not MPRIS): dim 3 min,
    # lock 5 min, screens off 5.5 min, suspend 15 min unless audio is playing.
    # Noctalia also locks on logind PrepareForSleep (lockscreen.lock_before_suspend, default on).
    # All of it is held off while a Claude session is working (claude-idle.nix).
    settings.idle = {
      # frigate adds a backlight "dim" behavior (hosts/frigate/default.nix).
      behavior_order = [
        "lock"
        "screen-off"
        "suspend"
      ];
      behavior.lock = {
        timeout = 300;
        action = "lock";
      };
      behavior.screen-off = {
        timeout = 330;
        action = "screen_off";
      };
      # Music players (Spotify, background tabs) don't inhibit idle, so check MPRIS here.
      behavior.suspend = {
        timeout = 900;
        action = "command";
        command = "${pkgs.playerctl}/bin/playerctl -a status 2>/dev/null | ${pkgs.gnugrep}/bin/grep -q Playing || ${pkgs.systemd}/bin/systemctl suspend";
      };
    };
    package = inputs.noctalia.packages.${pkgs.stdenv.hostPlatform.system}.default;
  };

  home.packages = with pkgs; [
    # 26.11's cargo setup hook makes -sys crates link system libraries
    # (LIBSQLITE3_SYS_USE_PKG_CONFIG=1), overriding rusqlite's "bundled" feature, and
    # upstream's package.nix doesn't provide sqlite: link fails on -lsqlite3 without this.
    (inputs.ai-usagebar.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
      nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.pkg-config ];
      buildInputs = (old.buildInputs or [ ]) ++ [ pkgs.sqlite ];
    }))
  ];
}
