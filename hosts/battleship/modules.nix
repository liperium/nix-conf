let
  modDir = ../../modules;
  modDesktop = ../../modules/desktop;
  modDev = ../../modules/desktop/dev;
  modEnvironments = ../../modules/desktop/environment;
  currentDir = ./.;
in
{
  imports = [
    # Base
    "${modDir}"

    # Additional System
    "${modDir}/hardware/btrfs.nix"
    "${modDir}/hardware/ssd.nix"
    "${modDir}/hardware/dual-boot.nix"
    "${modDir}/hardware/limine.nix"
    "${modDir}/docker.nix"
    "${modDir}/wireguard.nix"

    # Desktop env
    "${modEnvironments}/niri"

    # Basic apps
    "${modDesktop}"
    "${modDesktop}/yubikey.nix"
    "${modDesktop}/printer.nix"
    "${modDesktop}/attic.nix"
    "${modDesktop}/kdeconnect"
    "${modDesktop}/virt.nix"
    "${modDesktop}/gaming/default.nix"

    # Desktop Additionals
    "${modDev}"
    (modDev + "/mapgears.nix")
    (modDev + "/claude-skills.nix")
    "${modDev}/universidad.nix"
  ];
}
