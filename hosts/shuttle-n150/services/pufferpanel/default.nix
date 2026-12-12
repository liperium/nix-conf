{ pkgs, lib, ... }:
{
  # Off-site backup (see ../backup, which also copies the game worlds).
  shuttle.backup = {
    paths = [ "/var/lib/pufferpanel" ];
    # Only the worlds are kept; the game installs are re-downloaded.
    exclude = [ "/var/lib/pufferpanel/servers" ];
    units = [ "pufferpanel" ];
    owners."/var/lib/pufferpanel" = "pufferpanel";
  };

  # Game server port (was unlabeled in security.nix).
  networking.firewall.allowedUDPPorts = [ 2456 ];

  systemd.services.pufferpanel = {
    serviceConfig = {
      DynamicUser = lib.mkForce false;
      PrivateUsers = lib.mkForce false;
      User = "pufferpanel";
      Group = "pufferpanel";
    };
  };

  users.users.pufferpanel = {
    isSystemUser = true;
    group = "pufferpanel";
    home = "/var/lib/pufferpanel";
    createHome = true;
  };

  users.groups.pufferpanel = { };
  services.pufferpanel = {
    enable = true;
    extraPackages = with pkgs; [
      bash
      curl
      gawk
      gnutar
      gzip
      depotdownloader
      jdk21
    ];
    package = pkgs.buildFHSEnv {
      name = "pufferpanel-fhs";
      runScript = lib.getExe pkgs.pufferpanel;
      targetPkgs =
        pkgs': with pkgs'; [
          icu
          openssl
          zlib
          # Valheim
          libpulseaudio
          gccNGPackages_15.libatomic
          steamcmd
          glibc
          libgcc
          SDL2
          libGL
          libx11
          libxcursor
          libxrandr
          libxi
          libxext
          libxkbcommon
          dotnet-runtime
        ];
    };
    environment = {
      PUFFER_WEB_HOST = ":2556";
      PUFFER_PANEL_REGISTRATIONENABLED = "false";
    };
  };

  shuttle.sites.pufferpanel = {
    host = "pp.mur.mattysgervais.com";
    exposure = "internal";
    upstream = "127.0.0.1:2556";
    homer = {
      enable = true;
      group = "Infra";
      order = 50;
      subtitle = "Game servers";
      icon = "pufferpanel";
    };
    monitor.name = "PufferPanel";
  };
}
