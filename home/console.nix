{ config, pkgs, ... }:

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

  # The catppuccin module is imported on every host but only themes GUI hosts (desktop.nix
  # turns it on). Setting autoEnable explicitly silences its "will soon auto enroll" warning.
  catppuccin.autoEnable = pkgs.lib.mkDefault false;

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
  # lsd: fish aliases ls, ll, la, lt (tree), lla; theme from catppuccin.lsd.
  # `ll -g` adds the git status column.
  programs.lsd = {
    enable = true;
    settings = {
      date = "relative";
      sorting.dir-grouping = "first";
      # Clickable file names (foot supports OSC 8).
      hyperlink = "auto";
    };
  };
  #Direnv
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
    # No "direnv: export +AR +AS ..." line on every load.
    config.global.hide_env_diff = true;
    # Hook is sourced from a build-time file in programs.fish below.
    enableFishIntegration = false;
  };
  programs.fish = {
    enable = true;
    # Git fetch on entering a git directory: at most every 10 min per repo
    # (failures included), detached, and bounded so a dead remote or a
    # credential prompt can never leave ssh processes piling up.
    interactiveShellInit = ''
      function __git_fetch_on_cd --on-variable PWD
        set -l gitdir (command git rev-parse --absolute-git-dir 2>/dev/null); or return
        set -l stamp $gitdir/fetch-on-cd-stamp
        if test -e $stamp
          test (path mtime --relative $stamp) -lt 600; and return
        end
        command touch $stamp 2>/dev/null; or return
        env GIT_TERMINAL_PROMPT=0 \
          GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=5" \
          ${pkgs.util-linux}/bin/setsid -f \
          ${pkgs.coreutils}/bin/timeout -k 2 20 git fetch --quiet \
          </dev/null >/dev/null 2>&1
      end
      # direnv hook generated at build time (HM's integration runs `direnv hook fish` on every start).
      source ${
        pkgs.runCommand "direnv-hook.fish" { }
          "${config.programs.direnv.package}/bin/direnv hook fish > $out"
      }

      # Silent unless ~/nix-conf needs attention; never blocks on the network.
      ${nix-conf-sync-check}/bin/nix-conf-sync-check shell
    '';
  };
}
