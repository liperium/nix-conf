{
  lib,
  config,
  pkgs,
  inputs,
  ...
}:
{
  time.timeZone = lib.mkForce "America/Montreal";

  imports = [
    ./hardware-configuration.nix
    ./modules.nix
  ];

  networking.hostName = "frigate";
  networking.firewall.enable = false;

  # Notify desktop user when Wi-Fi requires captive-portal sign-in.
  networking.networkmanager.dispatcherScripts = [
    {
      type = "basic";
      source = pkgs.writeShellScript "captive-portal-notify" ''
        #!/usr/bin/env bash
        set -euo pipefail

        [ "''${2:-}" = "connectivity-change" ] || exit 0

        status=$(${pkgs.networkmanager}/bin/nmcli networking connectivity)
        [ "$status" = "portal" ] || exit 0

        user="liperium"
        uid=$(id -u "$user")

        ${pkgs.systemd}/bin/systemd-run --quiet --collect --uid="$uid" \
          --setenv="DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus" \
          --setenv="XDG_RUNTIME_DIR=/run/user/$uid" \
          -- ${pkgs.bash}/bin/bash -c '
            action=$(${pkgs.libnotify}/bin/notify-send -u critical -a "Network" \
              -A open="Open neverssl.com" \
              "Wi-Fi sign-in required" "This network needs you to log in in a browser.")
            [ "$action" = "open" ] && ${pkgs.xdg-utils}/bin/xdg-open http://neverssl.com
          '
      '';
    }
  ];

  # Bootloader: Limine (modules/hardware/limine.nix). No visible menu: quiet hides it, and a
  # key pressed during the 1s timeout shows it. timeout = 0 would leave no way to reach it,
  # i.e. no way to boot an older generation.
  boot.loader.timeout = 1;
  boot.loader.limine.extraConfig = "quiet: yes";
  boot.loader.limine.style.interface.resolution = "2256x1504"; # native eDP panel

  boot.initrd.luks.devices."luks-2a9c4cee-d3a3-41ce-9d46-f48a7cf2d703".device =
    "/dev/disk/by-uuid/2a9c4cee-d3a3-41ce-9d46-f48a7cf2d703";

  # NVMe: skip dm-crypt's work queues (they stall the desktop under heavy I/O) and pass
  # TRIM through, otherwise fstrim does nothing.
  boot.initrd.luks.devices."luks-2a9c4cee-d3a3-41ce-9d46-f48a7cf2d703" = {
    bypassWorkqueues = true;
    allowDiscards = true;
  };
  boot.initrd.luks.devices."luks-a462c7b3-ba91-4767-9091-df2990af5a96" = {
    bypassWorkqueues = true;
    allowDiscards = true;
  };

  # zram only: once it filled, the disk swap behind LUKS froze the machine. No hibernation here.
  swapDevices = lib.mkForce [ ];

  # sched_ext: bpfland favours tasks that sleep/wake often (browser, compositor,
  # terminal) over CPU hogs (compilers), so builds don't starve the desktop.
  # Its default --primary-domain=auto follows the active power profile
  # (slow cores first on power-saver), like lavd's --autopower did.
  # Comment out to go back to the kernel's default scheduler.
  services.scx-loader = {
    enable = true;
    config.default_sched = "scx_bpfland";
  };

  # FW Update
  services.fwupd.enable = true;
  # Fingerprint
  services.fprintd.enable = true;
  # noctalia lock screen talks to fprintd over D-Bus itself and authenticates the password via the
  # `login` PAM service; pam_fprintd there would fight for the sensor. TTYs and the greeter
  # (greetd's PAM is a substack of `login`) use it too, so login stays password-only: the
  # password is what unlocks the keyring, and pam_fprintd would block the greeter's prompt.
  security.pam.services.login.fprintAuth = false;

  # Dim the backlight before noctalia's idle lock (home/noctalia.nix). Laptop only: desktops have
  # no backlight, and without -c brightnessctl would grab a keyboard LED instead.
  home-manager.users.liperium.programs.noctalia.settings.idle.behavior.dim = {
    timeout = 180;
    action = "command";
    command = "${pkgs.brightnessctl}/bin/brightnessctl -c backlight -s set 10%";
    resume_command = "${pkgs.brightnessctl}/bin/brightnessctl -c backlight -r";
  };
  # input: fingerprint reader access, https://wiki.archlinux.org/title/Fprint
  # adm: was in base as "system76 stuff?", kept here pending a reason to drop it.
  users.users.liperium.extraGroups = [
    "input"
    "adm"
  ];

  environment.systemPackages = with pkgs; [
    fprintd
    nvtopPackages.intel
    bluez
    bluez-tools
    easyeffects
    #omnissa-horizon-client
  ];

  services.udev.extraRules = ''
    SUBSYSTEM=="power_supply", ATTR{type}=="Mains", ATTR{online}=="1", RUN+="${pkgs.power-profiles-daemon}/bin/powerprofilesctl set balanced"
    SUBSYSTEM=="power_supply", ATTR{type}=="Mains", ATTR{online}=="0", RUN+="${pkgs.power-profiles-daemon}/bin/powerprofilesctl set power-saver"
  '';
  system.stateVersion = "24.11";
}
