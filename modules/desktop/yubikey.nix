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
    # SSH goes through GNOME keyring's gcr-ssh-agent (modules/desktop/default.nix), unlocked at
    # login. gpg-agent's SSH socket would take over SSH_AUTH_SOCK and re-ask the key passphrase
    # whenever its cache expires; it only held an imported copy of ~/.ssh/id_ed25519 anyway.
    enableSSHSupport = false;
  };
}
