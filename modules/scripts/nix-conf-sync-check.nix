{ pkgs }:
pkgs.writeShellApplication {
  name = "nix-conf-sync-check";
  # util-linux: flock + setsid. nixos-version comes from the system PATH
  # (missing on non-NixOS, which the script treats as "unknown").
  runtimeInputs = [
    pkgs.git
    pkgs.openssh
    pkgs.libnotify
    pkgs.coreutils
    pkgs.util-linux
  ];
  text = builtins.readFile ./nix-conf-sync-check.sh;
}
