{ lib, pkgs, ... }:
let
  # Monitors are declarative: kuma-sync (below) rewrites the DB to match this
  # list on every start. Anything added or edited in the web UI is reverted or
  # deleted on the next restart, so change monitors here.
  #
  # Tags decide who gets told:
  #   public   - things hosted for outside; alert on ntfy
  #   internal - *.mur, LAN/WireGuard only; no alerts, more retries
  monitor =
    tag:
    {
      name,
      url,
      acceptedStatusCodes ? [ "200-499" ],
      expiryNotification ? true,
    }:
    {
      inherit
        name
        url
        acceptedStatusCodes
        expiryNotification
        ;
      tags = [ tag ];
      interval = 60;
      retryInterval = 60;
      timeout = 48;
      # A monitor only goes DOWN (and alerts) after this many failed retries,
      # so one slow response doesn't page.
      maxretries = if tag == "public" then 2 else 3;
    };
  public = monitor "public";
  internal = monitor "internal";

  spec = {
    tags = {
      public = "#DC2626";
      internal = "#4B5563";
    };

    notifications = [
      {
        name = "ntfy";
        tags = [ "public" ];
        config = {
          type = "ntfy";
          ntfyserverurl = "https://ntfy.sh";
          ntfytopic = "FkFtiV69AO4i21vg"; # same topic as ZFS ZED
          ntfyPriority = 5;
          ntfyPriorityDown = 5;
          ntfyAuthenticationMethod = "none";
          ntfyUseTemplate = false;
        };
      }
    ];

    monitors = [
      (public { name = "Jellyfin"; url = "https://jellyfin.mattysgervais.com"; })
      (public { name = "Seerr"; url = "https://seerr.mattysgervais.com"; })
      (public { name = "Nextcloud"; url = "https://nextcloud.mattysgervais.com"; })
      (public { name = "ConvertX"; url = "https://convertx.mattysgervais.com"; })
      (public { name = "PDF Tools"; url = "https://pdf.mattysgervais.com"; })
      (public { name = "Immich"; url = "https://immich.mattysgervais.com"; })
      (public { name = "MTG Scraper"; url = "https://mtg.mattysgervais.com"; })
      (public { name = "MTG Deck"; url = "https://mtg-deck.mattysgervais.com"; })
      (public { name = "Authelia"; url = "https://auth.mattysgervais.com"; })
      (public { name = "Home Assistant"; url = "https://hass.mattysgervais.com"; })
      (public { name = "Countdown"; url = "https://countdown.mattysgervais.com"; })
      (public { name = "Jeux"; url = "https://jeux.mattysgervais.com"; })
      (public {
        name = "ML-Production";
        url = "https://ml-production.com";
        acceptedStatusCodes = [ "200-299" ];
        expiryNotification = false;
      })
      (public {
        name = "ML-Ninja";
        url = "https://ml-ninja.gsol.ca";
        acceptedStatusCodes = [ "200-299" ];
        expiryNotification = false;
      })

      (internal { name = "Sonarr"; url = "https://sonarr.mur.mattysgervais.com"; })
      (internal { name = "Radarr"; url = "https://radarr.mur.mattysgervais.com"; })
      (internal { name = "Prowlarr"; url = "https://prowlarr.mur.mattysgervais.com"; })
      (internal { name = "Bazarr"; url = "https://bazarr.mur.mattysgervais.com"; })
      (internal { name = "AdGuard"; url = "https://adguard.mur.mattysgervais.com"; })
      (internal { name = "Uptime Kuma"; url = "https://kuma.mur.mattysgervais.com"; })
      (internal { name = "PufferPanel"; url = "https://pp.mur.mattysgervais.com"; })
      (internal {
        name = "Unifi";
        url = "https://unifi.mur.mattysgervais.com";
        acceptedStatusCodes = [ "200-299" ];
        expiryNotification = false;
      })
    ];
  };

  specFile = pkgs.writeText "uptime-kuma-spec.json" (builtins.toJSON spec);
in
{
  services.uptime-kuma = {
    enable = true;
    settings = {
      UPTIME_KUMA_HOST = "0.0.0.0";
    };
  };

  systemd.services.uptime-kuma.serviceConfig.ExecStartPre = [
    "${lib.getExe pkgs.python3} ${./sync.py} /var/lib/uptime-kuma/kuma.db ${specFile}"
  ];
}
