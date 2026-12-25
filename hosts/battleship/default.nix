{ pkgs, inputs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ./modules.nix
    ./impermanence.nix
    ./gpu.nix
    inputs.vscode-server.nixosModules.default
  ];

  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  networking.hostName = "battleship";

  environment.systemPackages = with pkgs; [
    nvtopPackages.amd
    gparted
    rkdeveloptool
    minicom
    # unstable.llmfit
    # unstable.vllm
    # unstable.jan
    # unstable.ollama-rocm
  ];
  # CPU wattage in MangoHud: the sensor is root-only by default (PLATYPUS side channel).
  services.udev.extraRules = ''
    SUBSYSTEM=="powercap", KERNEL=="intel-rapl:0", RUN+="${pkgs.coreutils}/bin/chgrp wheel /sys%p/energy_uj", RUN+="${pkgs.coreutils}/bin/chmod 440 /sys%p/energy_uj"
  '';

  #virtualisation.waydroid.enable = true;
  #virtualisation.waydroid.package = pkgs.waydroid-nftables;

  services.vscode-server.enable = true;

  # Bambu Studio (3D printer slicer); flatpak setup lives in modules/desktop/default.nix.
  services.flatpak.packages = [ "com.bambulab.BambuStudio" ];

  # sched_ext: bpfland favours tasks that sleep/wake often (browser, compositor,
  # terminal, games) over CPU hogs (compilers), so builds don't starve the desktop.
  # Comment out to go back to the kernel's default scheduler.
  services.scx-loader = {
    enable = true;
    config.default_sched = "scx_bpfland";
  };

  # Limine itself: modules/hardware/limine.nix.
  boot.loader = {
    timeout = 5;

    limine = {
      style.interface.branding = "battleship";
      # Both monitors are 2560x1440; without this the menu is low-res and upscaled.
      style.interface.resolution = "2560x1440";

      # Windows sits on its own ESP (nvme0n1p1), which Limine does not
      # auto-discover, so chainload its boot manager by partition GUID.
      extraEntries = ''
        /Windows
            protocol: efi
            path: guid(b8aa925c-1c9a-4512-9e80-879b8a2aef72):/EFI/Microsoft/Boot/bootmgfw.efi
      '';
    };
  };

  # Noctalia session menu with a "Reboot to Windows" button (script: modules/hardware/dual-boot.nix).
  # Setting `actions` replaces noctalia's default list, so the defaults are repeated here.
  home-manager.users.liperium.programs.noctalia.settings.shell.session.actions = [
    {
      action = "lock";
      shortcut = "1";
    }
    {
      action = "logout";
      shortcut = "2";
    }
    {
      action = "lock_and_suspend";
      shortcut = "3";
    }
    {
      action = "reboot";
      shortcut = "4";
    }
    {
      action = "command";
      label = "Reboot to Windows";
      glyph = "brand-windows";
      # Passwordless sudo rule: modules/hardware/dual-boot.nix. The countdown guards against misclicks.
      command = "/run/wrappers/bin/sudo -n /run/current-system/sw/bin/reboot-to-windows";
      countdown_seconds = 5;
      shortcut = "5";
    }
    {
      action = "shutdown";
      variant = "destructive";
      shortcut = "6";
    }
  ];

  # ROCM
  # nixpkgs.config.rocmSupport = true;
  # systemd.tmpfiles.rules =
  #   let
  #     rocmEnv = pkgs.symlinkJoin {
  #       name = "rocm-combined";
  #       paths = with pkgs.rocmPackages; [
  #         rocblas
  #         hipblas
  #         clr
  #       ];
  #     };
  #   in
  #   [
  #     "L+    /opt/rocm   -    -    -     -    ${rocmEnv}"
  #   ];

  system.stateVersion = "24.11";
}
