{
  config,
  pkgs,
  lib,
  inputs,
  ...
}:
let
  #protonup-rs = pkgs.callPackage ./protonup-rs/default.nix { };
in
{
  imports = [ inputs.nix-flatpak.nixosModules.nix-flatpak ];
  services.flatpak = {
    enable = true;
    packages = [ "io.github.Cockatrice.cockatrice" ];
  };

  # Tools
  programs.gamemode.enable = true;
  programs.gamescope.enable = true;

  # GameMode for every Steam game, without launch options. Preloading it into Steam itself
  # would keep it on whenever Steam is open; `reaper` wraps each game and exits with it.
  systemd.user.services.gamemode-steam = {
    description = "Turn on GameMode while a Steam game runs";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    path = [
      pkgs.procps
      config.programs.gamemode.package
    ];
    script = ''
      declare -A seen
      while sleep 5; do
        # Anchored, or any shell or editor mentioning this text would match too
        for pid in $(pgrep -f '^[^ ]*reaper SteamLaunch AppId='); do
          # -r toggles, so ask only once per game
          [[ -v seen[$pid] ]] && continue
          gamemoded -r"$pid" && seen[$pid]=1
        done
      done
    '';
  };

  users.users.liperium = {
    # Lets GameMode change the CPU governor (its polkit rule checks this group)
    extraGroups = [ "gamemode" ];
    packages = with pkgs; [
      # Tools
      mangohud
      goverlay
      # Wine
      wineWow64Packages.waylandFull
      winetricks

      # Launchers
      #lutris
      faugus-launcher
      (heroic.override {
        extraPkgs = pkgs: [
          pkgs.gamemode
        ];
      })

      # Games
      prismlauncher
      temurin-bin-8
      temurin-bin-17
      #starsector
    ];
  };
  nixpkgs.config.packageOverrides = pkgs: {
    steam = pkgs.steam.override {
      # MangoHud on every Vulkan/Proton game. Opt out per game: DISABLE_MANGOHUD=1 %command%
      extraEnv.MANGOHUD = true;
      extraPkgs =
        pkgs: with pkgs; [
          mangohud
          libxcursor
          libxi
          libxinerama
          libxscrnsaver
          libpng
          libpulseaudio
          libvorbis
          stdenv.cc.cc.lib
          libkrb5
          keyutils
        ];
    };
  };
  # Save backups land in the Nextcloud-synced folder; restore with `ludusavi restore` on the other PC.
  # Config is a read-only store symlink, so GUI setting changes won't persist.
  home-manager.users.liperium.services.ludusavi = {
    enable = true;
    settings = {
      manifest.url = "https://raw.githubusercontent.com/mtkennerly/ludusavi-manifest/master/data/manifest.yaml";
      roots = [
        {
          path = "~/.local/share/Steam";
          store = "steam";
        }
        {
          path = "~/.config/heroic";
          store = "heroic";
        }
      ];
      backup.path = "~/Documents/Nextcloud/Games/ludusavi";
      # Skip games Steam Cloud already syncs
      backup.filter.cloud = {
        exclude = true;
        steam = true;
      };
      restore.path = "~/Documents/Nextcloud/Games/ludusavi";
      customGames = [
        {
          name = "Starsector";
          files = [
            "~/.local/share/starsector/saves"
            "~/.local/share/starsector/mods"
          ];
        }
        # Settings/keybinds/addon SavedVariables only; addons themselves come from WowUp
        {
          name = "World of Warcraft";
          files = [ "~/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_retail_/WTF" ];
        }
      ];
    };
  };

  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true; # Open ports in the firewall for Steam Remote Play
    dedicatedServer.openFirewall = true; # Open ports in the firewall for Source Dedicated Server
    gamescopeSession.enable = true;
    extraCompatPackages = with pkgs; [
      proton-ge-bin
    ];

  };
}
