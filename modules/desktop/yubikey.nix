{
  config,
  pkgs,
  lib,
  dconf,
  inputs,
  ...
}:

{
  # Yubico Authenticator (TOTP codes from the key).
  imports = [ inputs.nix-flatpak.nixosModules.nix-flatpak ];
  services.flatpak = {
    enable = true;
    packages = [ "com.yubico.yubioath" ];
  };

  services.udev.packages = [ pkgs.yubikey-personalization ];

  programs.gnupg.agent = {
    enable = true;
    enableSSHSupport = true;
  };
}
