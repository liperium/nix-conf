{ pkgs, ... }:

{
  imports = [
    ./niri-conf.nix
    ../dolphin.nix
    ../noctalia.nix
    ../claude-idle.nix
  ];

  home.packages = with pkgs; [
    brightnessctl
    niri
  ];

  programs.foot = {
    enable = true;
    # `foot --server` user service (graphical-session.target); Mod+Q opens footclient windows.
    server.enable = true;
    settings = {
      main = {
        # Every window is a new zellij session; its panes use $SHELL (fish).
        # `foot -e <cmd>` still runs just <cmd>.
        shell = "${pkgs.zellij}/bin/zellij";
        font = "JetBrainsMono Nerd Font:size=12";
      };
      colors-dark = {
        alpha = 0.9;
      };
    };
  };
}
