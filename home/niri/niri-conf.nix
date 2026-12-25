{ pkgs, ... }:

let
  # Same derivation as the one console.nix puts on PATH.
  nix-conf-sync-check = pkgs.callPackage ../../modules/scripts/nix-conf-sync-check.nix { };
in
{
  # KDE polkit agent: starts PAM immediately and shows its info messages, so
  # fprintd ("Place your finger...") works on frigate. QT_QPA_PLATFORMTHEME=kde
  # makes it pick up the Catppuccin kdeglobals (same reason as Dolphin's wrapper).
  systemd.user.services.polkit-kde-agent = {
    Unit = {
      Description = "polkit-kde authentication agent";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.kdePackages.polkit-kde-agent-1}/libexec/polkit-kde-authentication-agent-1";
      Environment = [ "QT_QPA_PLATFORMTHEME=kde" ];
      Restart = "on-failure";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Tray apps as user services ordered after noctalia (owns the tray), replacing
  # niri spawn-at-startup + "sleep" race hacks. Hooked on xdg-desktop-autostart.target (like
  # systemd's own XDG autostart units), not graphical-session.target: noctalia is After that
  # target, so WantedBy it + After noctalia is an ordering cycle and systemd drops the job.
  systemd.user.services = {
    noctalia.Unit.Before = [ "xdg-desktop-autostart.target" ];
    nextcloud-client = {
      Unit = {
        Description = "Nextcloud client";
        After = [ "noctalia.service" ];
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "${pkgs.nextcloud-client}/bin/nextcloud --background";
        Restart = "on-failure";
        RestartSec = 5;
      };
      Install.WantedBy = [ "xdg-desktop-autostart.target" ];
    };
    discord = {
      Unit = {
        Description = "Discord";
        After = [ "noctalia.service" ];
        PartOf = [ "graphical-session.target" ];
      };
      Service.ExecStart = "${pkgs.unstable.discord}/bin/discord --start-minimized";
      Install.WantedBy = [ "xdg-desktop-autostart.target" ];
    };
    # tailscaled comes from the system (modules/desktop/dev/universidad.nix).
    tailscale-systray = {
      Unit = {
        Description = "Tailscale systray";
        After = [ "noctalia.service" ];
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "/run/current-system/sw/bin/tailscale systray";
        Restart = "on-failure";
        RestartSec = 5;
      };
      Install.WantedBy = [ "xdg-desktop-autostart.target" ];
    };
  };

  # Desktop notification when ~/nix-conf drifts from origin or the running
  # system needs a rebuild (only on state changes). Runs after noctalia, which
  # owns org.freedesktop.Notifications and reports ready only once it does.
  systemd.user.services.nix-conf-sync-check = {
    Unit = {
      Description = "Check nix-conf git sync status";
      After = [
        "graphical-session.target"
        "noctalia.service"
      ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${nix-conf-sync-check}/bin/nix-conf-sync-check notify";
    };
  };
  systemd.user.timers.nix-conf-sync-check = {
    Unit = {
      Description = "Check nix-conf git sync status periodically";
      PartOf = [ "graphical-session.target" ];
    };
    Timer = {
      OnActiveSec = "1min";
      OnUnitActiveSec = "30min";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  xdg.configFile."niri/config.kdl".text = ''
    input {
        keyboard {
            xkb {
                layout "us"
                variant "alt-intl"
            }
            numlock
        }
        mouse {
            // natural-scroll disabled on desktop
        }
        touchpad {
            natural-scroll
            tap
        }
        warp-mouse-to-focus
        focus-follows-mouse
    }

    output "eDP-1" {
        scale 1.25
        position x=0 y=0
    }
    output "Philips Consumer Electronics Company PHL 221B8L 0x0000C50B" {
        mode "1920x1080@60.000"
        scale 1
        position x=1805 y=0
    }
    output "Dell Inc. DELL E228WFP WT81483O117I" {
        mode "1680x1050@59.883"
        scale 1
        position x=3725 y=0
    }

    output "DP-1" {
        mode "2560x1440@239.970"
        scale 1.25
        // Off on the desktop; the steam_app window rule turns it on
        variable-refresh-rate on-demand=true
    }

    output "DP-2" {
        mode "2560x1440@164.802"
        scale 1.25
    }

    layout {
        gaps 8

        focus-ring {
            off
        }

        border {
            on
            width 2
            active-color "#b7bdf8"
            inactive-color "#6e738d"
        }
    }

    // Corner radius for all windows
    window-rule {
        geometry-corner-radius 8
        clip-to-geometry true
    }

    // Proton games: refresh the monitor when a frame is ready.
    // Native Wayland Proton (PROTON_ENABLE_WAYLAND=1) uses the .exe name as app-id.
    window-rule {
        match app-id="^steam_app_"
        match app-id=r#"\.exe$"#
        variable-refresh-rate true
    }

    prefer-no-csd

    screenshot-path "~/Pictures/Screenshots/Screenshot from %Y-%m-%d %H-%M-%S.png"

    environment {
        XCURSOR_SIZE "24"
        QT_QPA_PLATFORM "wayland"
        QT_QPA_PLATFORMTHEME "qt6ct"
        QT_WAYLAND_DISABLE_WINDOWDECORATION "1"
        QT_AUTO_SCREEN_SCALE_FACTOR "1"
        NIXOS_OZONE_WL "1"
        WEBRTC_USE_PIPEWIRE "1"
    }

    // Screen share / portals: sync env into D-Bus activation + systemd --user.
    spawn-at-startup "${pkgs.dbus}/bin/dbus-update-activation-environment" "--systemd" "--all"
    spawn-at-startup "gnome-keyring-daemon" "--start" "--components=secrets"
    spawn-at-startup "systemctl" "--user" "start" "xembed-sni-proxy"
    spawn-at-startup "systemctl" "--user" "start" "noctalia"

    binds {
        // Media keys
        XF86AudioRaiseVolume { spawn "noctalia" "msg" "volume-up"; }
        XF86AudioLowerVolume { spawn "noctalia" "msg" "volume-down"; }
        XF86AudioMicMute     { spawn "noctalia" "msg" "mic-mute"; }
        XF86AudioMute        { spawn "noctalia" "msg" "volume-mute"; }
        XF86AudioPlay        { spawn "noctalia" "msg" "media" "toggle"; }
        XF86AudioPause       { spawn "noctalia" "msg" "media" "toggle"; }
        XF86AudioNext        { spawn "noctalia" "msg" "media" "next"; }
        XF86AudioPrev        { spawn "noctalia" "msg" "media" "previous"; }
        XF86MonBrightnessUp   { spawn "brightnessctl" "s" "+5%"; }
        XF86MonBrightnessDown { spawn "brightnessctl" "--min-value=2%" "s" "5%-"; }

        // Window management
        Mod+C   { close-window; }
        Mod+M   { quit; }
        Mod+V   { toggle-window-floating; }
        Mod+F   { fullscreen-window; }
        Mod+Tab { focus-column-right; }

        // Focus
        Mod+Left  { focus-column-left; }
        Mod+Right { focus-column-right; }
        Mod+Up    { focus-window-up; }
        Mod+Down  { focus-window-down; }

        // Wheel Scroll defaults niri
        Mod+Shift+WheelScrollDown      { focus-column-right; }
        Mod+Shift+WheelScrollUp        { focus-column-left; }
        Mod+Ctrl+Shift+WheelScrollDown { move-column-right; }
        Mod+Ctrl+Shift+WheelScrollUp   { move-column-left; }
        Mod+WheelScrollDown      cooldown-ms=150 { focus-workspace-down; }
        Mod+WheelScrollUp        cooldown-ms=150 { focus-workspace-up; }
        Mod+Ctrl+WheelScrollDown cooldown-ms=150 { move-column-to-workspace-down; }
        Mod+Ctrl+WheelScrollUp   cooldown-ms=150 { move-column-to-workspace-up; }

        // Move
        Mod+Shift+Left  { move-column-left; }
        Mod+Shift+Right { move-column-right; }
        Mod+Shift+Up    { move-window-up; }
        Mod+Shift+Down  { move-window-down; }

        // Workspaces
        Mod+1 { focus-workspace 1; }
        Mod+2 { focus-workspace 2; }
        Mod+3 { focus-workspace 3; }
        Mod+4 { focus-workspace 4; }
        Mod+5 { focus-workspace 5; }
        Mod+6 { focus-workspace 6; }
        Mod+7 { focus-workspace 7; }
        Mod+8 { focus-workspace 8; }
        Mod+9 { focus-workspace 9; }

        Mod+Shift+1 { move-column-to-workspace 1; }
        Mod+Shift+2 { move-column-to-workspace 2; }
        Mod+Shift+3 { move-column-to-workspace 3; }
        Mod+Shift+4 { move-column-to-workspace 4; }
        Mod+Shift+5 { move-column-to-workspace 5; }
        Mod+Shift+6 { move-column-to-workspace 6; }
        Mod+Shift+7 { move-column-to-workspace 7; }

        // Apps
        // footclient connects to the foot server; plain foot if the server isn't up.
        // -N: exit 0 once the window is open (otherwise it returns the shell's exit code
        // and a failed shell would spawn a second, plain foot).
        Mod+Q { spawn "sh" "-c" "footclient -N || foot"; }
        Mod+E { spawn "sh" "-c" "dolphin"; }
        Mod+S { spawn "noctalia" "msg" "panel-toggle" "launcher"; }

        // Screenshots (noctalia): region -> clipboard / region -> file / annotate / window
        Print { spawn "noctalia" "msg" "screenshot-region" "--no-save-to-file" "--copy-to-clipboard"; }
        Shift+Print { spawn "noctalia" "msg" "screenshot-region" "--save-to-file" "--no-copy-to-clipboard"; }
        Ctrl+Print { spawn "noctalia" "msg" "screenshot-annotate"; }
        Alt+Print { spawn "noctalia" "msg" "screenshot-window"; }
    }
    debug {
        honor-xdg-activation-with-invalid-serial
    }
  '';
}
