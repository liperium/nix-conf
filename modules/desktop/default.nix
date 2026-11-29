{ config
, pkgs
, lib
, inputs
, ...
}:

let
  # Personal sops age key, fetched from Bitwarden on demand (secure note "AGE KEY") so it never
  # sits on disk. rbw asks for the master password via pinentry when its vault is locked.
  sopsAgeKey = pkgs.writeShellApplication {
    name = "sops-age-key";
    runtimeInputs = [ pkgs.rbw pkgs.gnugrep ];
    text = ''
      # -o: take the key from anywhere in the item (notes, a field, trailing spaces/CR are fine)
      rbw get --full "AGE KEY" | grep -o -m1 -E 'AGE-SECRET-KEY-1[0-9A-Z]{58}'
    '';
  };
in
{
  # sops editing: no keys.txt on disk, sops runs this to get the key. One-time per desktop:
  #   rbw config set email <me>; rbw config set pinentry pinentry-gnome3; rbw login
  # (rbw, pinentry-gnome3 and sops-age-key are in environment.systemPackages below)
  environment.variables.SOPS_AGE_KEY_CMD = "sops-age-key";

  services.xserver.xkb = {
    layout = "us";
    variant = "alt-intl";
  };
  nixpkgs.config.permittedInsecurePackages = [ "electron-27.3.11" "electron-39.8.10" ];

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
    initrd.verbose = false;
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
  boot.kernel.sysctl = {
    # 100 = anon and file pages cost the same to reclaim. Less eager than the usual
    # zram 180 so a running game's working set isn't compressed while it's still hot.
    "vm.swappiness" = lib.mkDefault 100;
    # zram has no seek cost, so don't read ahead neighbouring pages.
    "vm.page-cluster" = 0;
  };

  users.users.liperium = {
    packages = with pkgs; [
      logseq
    ];
  };
  environment.systemPackages = [
    (pkgs.callPackage ./tolaria.nix { })
    pkgs.rbw
    pkgs.pinentry-gnome3
    sopsAgeKey
  ];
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

  services.flatpak.enable = true; # Slack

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
    jack.enable = true;
  };
}
