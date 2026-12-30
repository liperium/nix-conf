{
  config,
  lib,
  pkgs,
  ...
}:
{
  # Off-site backup (see ../backup).
  shuttle.backup = {
    paths = [ "/var/lib/jellyfin" ];
    exclude = [
      "/var/lib/jellyfin/metadata"
      "/var/lib/jellyfin/transcodes"
      "/var/lib/jellyfin/log"
    ];
    units = [ "jellyfin" ];
    owners."/var/lib/jellyfin" = "jellyfin";
  };

  services.jellyfin.enable = true; # 8096
  systemd.services.jellyfin.environment.LIBVA_DRIVER_NAME = "iHD";
  environment.systemPackages = [
    pkgs.jellyfin
    pkgs.jellyfin-web
    pkgs.jellyfin-ffmpeg
  ];
  # from https://wiki.nixos.org/wiki/Jellyfin
  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-ocl # generic OpenCL support, for all processors
      # For newer processors (Broadwell and higher, ca. 2014), use this paired with `LIBVA_DRIVER_NAME=iHD`:
      intel-media-driver
      intel-compute-runtime
      vpl-gpu-rt
    ];
  };

  # Wrong passwords.
  services.fail2ban.jails.jellyfin = {
    filter.Definition = {
      # Caddy's log, as Jellyfin's own only shows the proxy's address.
      datepattern = ''"ts":{EPOCH}'';
      failregex = ''^.*?"client_ip":"<ADDR>","proto":"[^"]*","method":"POST","host":"${lib.escapeRegex config.shuttle.sites.jellyfin.host}","uri":"(?i:(?:/emby|/mediabrowser)?/Users/(?:AuthenticateByName|[0-9a-f-]+/Authenticate))/?(?:\?[^"]*)?",.*"status":401,'';
    };
    settings = {
      logpath = "/var/log/caddy/access.log";
      backend = "auto";
      port = "http,https";
      maxretry = 10; # room for a family member's typos
      findtime = "30m";
      "bantime.maxtime" = "24h";
    };
  };

  shuttle.sites.jellyfin = {
    host = "jellyfin.mattysgervais.com";
    exposure = "public";
    upstream = "127.0.0.1:8096";
    homer = {
      enable = true;
      group = "Media";
      order = 10;
      subtitle = "Media server";
      # Homer's Emby card speaks Jellyfin's API too.
      type = "Emby";
      extra.libraryType = "series";
      proxy = {
        paths = [
          "/System/Info/Public"
          "/Items/Counts"
        ];
        headers = {
          Authorization = ''MediaBrowser Token="{env.JELLYFIN_API_KEY}"'';
          X-Emby-Token = "{env.JELLYFIN_API_KEY}";
        };
      };
      icon = "jellyfin";
    };
    monitor.name = "Jellyfin";
  };
}
