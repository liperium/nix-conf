{ lib, ... }:
# Limine on UEFI. Hosts set boot.loader.timeout, branding and any extra entries (dual boot).
{
  boot.loader = {
    systemd-boot.enable = false;
    efi.canTouchEfiVariables = true;

    limine = {
      enable = true;
      efiSupport = true;
      # Editing entries at boot allows passing init=/bin/sh, i.e. free root.
      enableEditor = false;
      # Each generation copies its kernel + initrd onto the ESP (/boot/limine/kernels,
      # identical files shared); ~50M per distinct kernel, and both ESPs are 511-600M.
      maxGenerations = lib.mkDefault 5;

      # Catppuccin Mocha (mauve accent), like the rest of the system. No wallpaper: the
      # default is a small NixOS PNG stretched to the screen; plain base color instead.
      # Hosts set style.interface.resolution to their panel, otherwise Limine keeps the
      # firmware's default mode (low-res, upscaled by the monitor).
      style = {
        wallpapers = [ ];
        backdrop = "1e1e2e";
        interface = {
          brandingColor = "cba6f7";
          helpColor = "a6e3a1";
        };
        graphicalTerminal = {
          font.scale = "2x2";
          background = "001e1e2e";
          foreground = "cdd6f4";
          brightBackground = "313244";
          brightForeground = "cdd6f4";
          palette = "45475a;f38ba8;a6e3a1;f9e2af;89b4fa;cba6f7;94e2d5;bac2de";
          brightPalette = "585b70;f38ba8;a6e3a1;f9e2af;89b4fa;cba6f7;94e2d5;a6adc8";
        };
      };
    };
  };
}
