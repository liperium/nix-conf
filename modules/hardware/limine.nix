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
    };
  };
}
