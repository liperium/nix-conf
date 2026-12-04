{ pkgs, ... }:

let
  nix-conf-sync-check = pkgs.callPackage ../modules/scripts/nix-conf-sync-check.nix { };
in
{
  imports = [
    # Everywhere
    ./helix
    ./zellij
    ./claude.nix
  ];
  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;

  home.username = "liperium";
  home.homeDirectory = "/home/liperium";

  home.stateVersion = "23.11"; # Please read the comment before changing.

  home.packages = with pkgs; [
    fastfetch
    dconf
    # needed for ark archives
    p7zip
    #rar
    # From default config modules
    #Basic Needs
    vulkan-tools
    # `nix-conf-sync-check` (status) by hand; `shell` runs in fish init below
    nix-conf-sync-check
  ];
  #Direnv
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
    # No "direnv: export +AR +AS ..." line on every load.
    config.global.hide_env_diff = true;
  };
  programs.fish = {
    enable = true;
    # Git fetch on enter a git directory
    interactiveShellInit = ''
        function __git_fetch_on_cd --on-variable PWD
        fish -c '
          if git rev-parse --is-inside-work-tree &>/dev/null
            git fetch --quiet
            commandline -f repaint
          end
        ' &
      end
      devenv hook fish | source

      # Silent unless ~/nix-conf needs attention; never blocks on the network.
      ${nix-conf-sync-check}/bin/nix-conf-sync-check shell
    '';
  };
}
