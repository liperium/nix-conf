{ pkgs, lib, ... }:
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
    units = [ "seerr" "sonarr" "radarr" "prowlarr" "bazarr" ];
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
      upstream = "127.0.0.1:5055";
      monitor.name = "Seerr";
    };
    prowlarr = {
      host = "prowlarr.mur.mattysgervais.com";
      exposure = "internal";
      upstream = "127.0.0.1:9696";
      monitor.name = "Prowlarr";
    };
    radarr = {
      host = "radarr.mur.mattysgervais.com";
      exposure = "internal";
      upstream = "127.0.0.1:7878";
      monitor.name = "Radarr";
    };
    sonarr = {
      host = "sonarr.mur.mattysgervais.com";
      exposure = "internal";
      upstream = "127.0.0.1:8989";
      monitor.name = "Sonarr";
    };
    bazarr = {
      host = "bazarr.mur.mattysgervais.com";
      exposure = "internal";
      upstream = "127.0.0.1:6767";
      monitor.name = "Bazarr";
    };
  };
}
