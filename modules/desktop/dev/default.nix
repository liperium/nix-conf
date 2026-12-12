{
  config,
  pkgs,
  lib,
  ...
}:

{
  # devenv auto-activation hook; static script, generated at build time instead
  # of running `devenv hook fish` on every shell start (~20 ms).
  # System-wide fish init, but devenv is only on liperium's PATH: skip it for root (sudo su).
  programs.fish.interactiveShellInit = ''
    if command -q devenv
      source ${
        pkgs.runCommand "devenv-hook.fish" { }
          "HOME=$TMPDIR ${pkgs.unstable.devenv}/bin/devenv hook fish > $out"
      }
    end
  '';

  users.users.liperium = {
    packages = with pkgs; [
      # General
      vscode-fhs
      unstable.devenv
      #github-desktop

      # Other IDEs
      #godot_4
      # blender

      # Languages - All the time on system - MAKE A SHELL DAMMIT
      #zig
      #cargo
    ];
  };
}
