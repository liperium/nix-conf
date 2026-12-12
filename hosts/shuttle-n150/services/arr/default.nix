{
  config,
  pkgs,
  lib,
  ...
}:
{
  # Off-site backup (see ../backup). Seerr keeps its state in /var/lib/jellyseerr.
  shuttle.backup = {
    paths = [
      "/var/lib/jellyseerr"
      "/var/lib/sonarr"
      "/var/lib/radarr"
      "/var/lib/prowlarr"
      "/var/lib/bazarr"
    ];
    exclude = [
      "/var/lib/*/MediaCover"
      "/var/lib/*/logs"
    ];
    units = [
      "seerr"
      "sonarr"
      "radarr"
      "prowlarr"
      "bazarr"
    ];
    owners = {
      "/var/lib/sonarr" = "sonarr";
      "/var/lib/radarr" = "radarr";
      "/var/lib/prowlarr" = "prowlarr";
      "/var/lib/bazarr" = "bazarr";
    };
  };

  services.prowlarr.enable = true; # 9696
  services.sonarr.enable = true; # 8989
  services.sonarr.group = "users";
  services.radarr.enable = true; # 7878
  services.radarr.group = "users";
  services.flaresolverr.enable = true; # 8191
  services.seerr.enable = true; # 5055 (was services.jellyseerr; state stays in /var/lib/jellyseerr)
  services.bazarr.enable = true; # 6767
  services.bazarr.group = "users";

  # Ensure files/dirs created by *arr services are group-writable so
  # bazarr (same `users` group) can write subtitles next to videos.
  systemd.services.radarr.serviceConfig.UMask = lib.mkForce "0002";
  systemd.services.sonarr.serviceConfig.UMask = lib.mkForce "0002";
  systemd.services.bazarr.serviceConfig.UMask = lib.mkForce "0002";
  systemd.services.bazarr.path = [ pkgs.mediainfo ];

  shuttle.sites = {
    seerr = {
      host = "seerr.mattysgervais.com";
      exposure = "public";
      upstream = "127.0.0.1:${toString config.services.seerr.port}";
      homer = {
        enable = true;
        group = "Media";
        order = 20;
        subtitle = "Requests";
        icon = "seerr";
      };
      monitor.name = "Seerr";
    };
    prowlarr = {
      host = "prowlarr.mur.mattysgervais.com";
      exposure = "internal";
      upstream = "127.0.0.1:${toString config.services.prowlarr.settings.server.port}";
      homer = {
        enable = true;
        group = "Downloads";
        order = 30;
        subtitle = "Indexers";
        type = "Prowlarr";
        proxy = {
          paths = [ "/api/v1/health" ];
          headers.X-Api-Key = "{env.PROWLARR_API_KEY}";
        };
        icon = "prowlarr";
      };
      monitor.name = "Prowlarr";
    };
    radarr = {
      host = "radarr.mur.mattysgervais.com";
      exposure = "internal";
      upstream = "127.0.0.1:${toString config.services.radarr.settings.server.port}";
      homer = {
        enable = true;
        group = "Downloads";
        order = 20;
        subtitle = "Movies";
        type = "Radarr";
        proxy = {
          paths = [
            "/api/v3/health"
            "/api/v3/queue"
            "/api/v3/queue/details"
            "/api/v3/wanted/missing"
          ];
          headers.X-Api-Key = "{env.RADARR_API_KEY}";
        };
        icon = "radarr";
      };
      monitor.name = "Radarr";
    };
    sonarr = {
      host = "sonarr.mur.mattysgervais.com";
      exposure = "internal";
      upstream = "127.0.0.1:${toString config.services.sonarr.settings.server.port}";
      homer = {
        enable = true;
        group = "Downloads";
        order = 10;
        subtitle = "TV Shows";
        type = "Sonarr";
        proxy = {
          paths = [
            "/api/v3/health"
            "/api/v3/queue"
            "/api/v3/wanted/missing"
          ];
          headers.X-Api-Key = "{env.SONARR_API_KEY}";
        };
        icon = "sonarr";
      };
      monitor.name = "Sonarr";
    };
    bazarr = {
      host = "bazarr.mur.mattysgervais.com";
      exposure = "internal";
      upstream = "127.0.0.1:${toString config.services.bazarr.listenPort}";
      homer = {
        enable = true;
        group = "Downloads";
        order = 40;
        subtitle = "Subtitles";
        icon = "bazarr";
      };
      monitor.name = "Bazarr";
    };
  };
}
