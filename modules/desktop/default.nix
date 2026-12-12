{
  config,
  pkgs,
  lib,
  inputs,
  ...
}:

let
  # Personal sops age key, fetched from Bitwarden on demand (secure note "AGE KEY") so it never
  # sits on disk. rbw asks for the master password via pinentry when its vault is locked.
  sopsAgeKey = pkgs.writeShellApplication {
    name = "sops-age-key";
    runtimeInputs = [
      pkgs.rbw
      pkgs.gnugrep
    ];
    text = ''
      # -o: take the key from anywhere in the item (notes, a field, trailing spaces/CR are fine)
      rbw get --full "AGE KEY" | grep -o -m1 -E 'AGE-SECRET-KEY-1[0-9A-Z]{58}'
    '';
  };
in
{
  # sops editing: no keys.txt on disk, sops runs this to get the key (sops-age-key is in
  # environment.systemPackages below). One-time per desktop: `rbw login`.
  environment.variables.SOPS_AGE_KEY_CMD = "sops-age-key";
  # Bitwarden login = my git email (already public in this repo's commits).
  home-manager.users.liperium.programs.rbw = {
    enable = true;
    settings = {
      email = (lib.findFirst (c: c ? user.email) { } config.programs.git.config).user.email;
      pinentry = pkgs.pinentry-gnome3;
    };
  };

  services.xserver.xkb = {
    layout = "us";
    variant = "alt-intl";
  };
  nixpkgs.config.permittedInsecurePackages = [
    "electron-27.3.11"
    "electron-39.8.10"
  ];

  # SSH: the shared user key (~/.ssh/id_ed25519) lives only on the desktops, passphrase-protected,
  # held by GNOME Keyring's gcr-ssh-agent. Shuttle never stores it: hop there with agent forwarding.
  programs.ssh.extraConfig = ''
    Host shuttle shuttle-n150
      HostName 192.168.1.10
      ForwardAgent yes

    Host *
      AddKeysToAgent yes
  '';
  boot.kernelPackages = pkgs.linuxPackages_zen;

  # Quiet graphical boot; hosts set boot.loader.timeout.
  boot = {
    plymouth = {
      enable = true;
      theme = "bgrt";
    };
    consoleLogLevel = 0;
    kernelParams = [
      "quiet"
      "splash"
      "boot.shell_on_fail"
      "loglevel=3"
      "rd.systemd.show_status=false"
      "rd.udev.log_level=3"
      "udev.log_priority=3"
    ];
  };

  # Compressed RAM swap; used before any disk swap thanks to higher priority.
  # memoryPercent is a cap, not a reservation: RAM is only taken as pages get swapped.
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50;
  };
  # Userspace OOM killer, same policy as Fedora/Ubuntu's systemd-oomd-defaults:
  # kill the worst cgroup when swap is >90% full (any slice, incl. docker/kind), or
  # when the user session stalls on memory >50% of the time for 20s. Stops the
  # minutes-long swap-thrash freezes that the kernel OOM killer reacts to far too late.
  systemd.oomd = {
    enable = true;
    settings.OOM = {
      SwapUsedLimit = "90%";
      DefaultMemoryPressureDurationSec = "20s";
    };
  };
  systemd.slices."-".sliceConfig.ManagedOOMSwap = "kill";
  # Plain drop-in: systemd.services."user@" would also inject PATH etc. into the user manager.
  systemd.packages = [
    (pkgs.writeTextDir "etc/systemd/system/user@.service.d/10-oomd.conf" ''
      [Service]
      ManagedOOMMemoryPressure=kill
      ManagedOOMMemoryPressureLimit=50%
    '')
  ];
  boot.kernel.sysctl = {
    # 100 = anon and file pages cost the same to reclaim. Less eager than the usual
    # zram 180 so a running game's working set isn't compressed while it's still hot.
    "vm.swappiness" = lib.mkDefault 100;
    # zram has no seek cost, so don't read ahead neighbouring pages.
    "vm.page-cluster" = 0;
    # Cap dirty page cache at a fixed size instead of 20% of RAM (GBs), so big writes
    # (Steam downloads) flush in small steady chunks instead of stalling the desktop.
    "vm.dirty_bytes" = 268435456; # 256 MB
    "vm.dirty_background_bytes" = 67108864; # 64 MB
  };

  # Out of memory: kill the heaviest cgroup instead of thrashing for minutes. oomd runs by
  # default but watches nothing until slices are opted in.
  systemd.oomd = {
    enableRootSlice = true;
    enableUserSlices = true;
  };
  # MGLRU thrash protection: never evict pages used in the last second; if that can't be
  # met the kernel OOM-kills rather than freezing the desktop.
  systemd.tmpfiles.rules = [ "w /sys/kernel/mm/lru_gen/min_ttl_ms - - - - 1000" ];

  # Builds only get CPU and disk the desktop isn't using.
  nix.daemonCPUSchedPolicy = "idle";
  nix.daemonIOSchedClass = "idle";

  # No containers at boot on desktops. The daemon is socket-activated (first `docker` command),
  # and on its first start of each boot it stops whatever the restart policies brought back
  # (kind nodes are `on-failure` and exit non-zero at shutdown, so they always return).
  # The /run flag keeps later daemon restarts (nixos-rebuild) from stopping running work.
  virtualisation.docker.enableOnBoot = false;
  systemd.services.docker.postStart = lib.mkIf config.virtualisation.docker.enable ''
    if [ ! -e /run/docker-boot-stopped ]; then
      touch /run/docker-boot-stopped
      ids=$(${config.virtualisation.docker.package}/bin/docker ps -q) || true
      [ -z "$ids" ] || ${config.virtualisation.docker.package}/bin/docker stop -t 10 $ids || true
    fi
  '';

  users.users.liperium = {
    packages = with pkgs; [
      logseq
    ];
  };
  environment.systemPackages = [
    (pkgs.callPackage ./tolaria.nix { })
    sopsAgeKey
    # System-wide (not home.packages) so polkit finds share/polkit-1/actions/com.bitwarden.Bitwarden.policy
    # in /run/current-system/sw/share; needed for biometric (fingerprint) unlock.
    pkgs.unstable.bitwarden-desktop
  ];

  # Browser biometric unlock (Zen, Firefox-based): no declarative manifest on purpose. With
  # "Allow browser integration" on, Bitwarden writes ~/.mozilla/native-messaging-hosts itself
  # (~/.mozilla exists) at every start; a read-only HM symlink there makes that write throw and
  # native messaging never starts. It skips Firefox entirely when ~/.mozilla is missing, so make
  # sure the directory exists.
  home-manager.users.liperium.home.activation.mozillaDir = ''
    mkdir -p "$HOME/.mozilla"
  '';
  #Fonts
  fonts = {
    enableDefaultPackages = true;
    packages = with pkgs; [
      nerd-fonts.jetbrains-mono
      noto-fonts
      noto-fonts-cjk-sans
      noto-fonts-color-emoji
    ];
    fontconfig = {
      enable = true;
      defaultFonts = {
        serif = [ "Noto Serif" ];
        sansSerif = [ "Noto Sans" ];
        monospace = [ "JetBrainsMono Nerd Font" ];
      };
    };
  };

  # Flatpak apps are declared with nix-flatpak's services.flatpak.packages in the module that
  # needs them (Slack: dev/mapgears.nix, Zotero: dev/universidad.nix, ...). Installed by the
  # flatpak-managed-install service after boot, not at rebuild; apps removed from the lists are
  # left installed (uninstallUnmanaged = false).
  imports = [ inputs.nix-flatpak.nixosModules.nix-flatpak ];
  services.flatpak = {
    enable = true;
    update.auto = {
      enable = true;
      onCalendar = "weekly";
    };
    packages = [ "rocks.spotifast.Spotifast" ];
  };

  # AppImage support
  programs.appimage.enable = true;
  programs.appimage.binfmt = true;

  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;
  services.blueman.enable = true;
  services.upower.enable = true;
  services.power-profiles-daemon.enable = true;

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };
}
