{
  lib,
  pkgs,
  config,
  ...
}:
let
  # Monitors are declarative: one per entry in `shuttle.sites` (../sites.nix)
  # with monitor.enable. kuma-sync (below) rewrites the DB to match on every
  # start; anything added or edited in the web UI is reverted or deleted on
  # the next restart.
  #
  # A site's exposure becomes the monitor's tag, which decides who gets told:
  #   public   - things hosted for outside; alert on ntfy
  #   internal - *.mur, LAN/WireGuard only; no alerts, more retries
  toMonitor = site: {
    inherit (site.monitor) name acceptedStatusCodes expiryNotification;
    url = "https://${site.host}";
    tags = [ site.exposure ];
    interval = 60;
    retryInterval = 60;
    timeout = 48;
    # A monitor only goes DOWN (and alerts) after this many failed retries,
    # so one slow response doesn't page.
    maxretries = if site.exposure == "public" then 2 else 3;
  };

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
          ntfytopic = config.shuttle.ntfyTopic; # same topic as ZFS ZED
          ntfyPriority = 5;
          ntfyPriorityDown = 5;
          ntfyAuthenticationMethod = "none";
          ntfyUseTemplate = false;
        };
      }
    ];

    monitors = map toMonitor monitored;

    # Read by the Homer dashboard's Uptime Kuma tile; also browsable at
    # /status/<slug>. One section per exposure.
    statusPage = {
      slug = config.shuttle.kumaStatusPage;
      title = "Shuttle";
      description = "Managed by nix-conf";
      groups = [
        {
          name = "Public";
          monitors = map (s: s.monitor.name) (lib.filter (s: s.exposure == "public") monitored);
        }
        {
          name = "Internal";
          monitors = map (s: s.monitor.name) (lib.filter (s: s.exposure == "internal") monitored);
        }
      ];
    };
  };

  monitored = lib.sortOn (s: s.monitor.name) (
    lib.filter (s: s.monitor.enable) (lib.attrValues config.shuttle.sites)
  );

  specFile = pkgs.writeText "uptime-kuma-spec.json" (builtins.toJSON spec);
in
{
  # Declared in nix-conf; only history (heartbeats) is left on disk, not backed up.
  shuttle.backup.exclude = [ "/var/lib/private/uptime-kuma" ];

  services.uptime-kuma = {
    enable = true;
    settings = {
      UPTIME_KUMA_HOST = "0.0.0.0";
    };
  };

  systemd.services.uptime-kuma.serviceConfig.ExecStartPre = [
    "${lib.getExe pkgs.python3} ${./sync.py} /var/lib/uptime-kuma/kuma.db ${specFile}"
  ];

  shuttle.sites.uptime-kuma = {
    host = "kuma.mur.mattysgervais.com";
    exposure = "internal";
    upstream = "127.0.0.1:${toString config.services.uptime-kuma.settings.PORT}";
    homer = {
      enable = true;
      group = "Infra";
      order = 30;
      subtitle = "Monitoring";
      # Overall status from the status page kuma-sync declares (see spec).
      type = "UptimeKuma";
      extra.slug = config.shuttle.kumaStatusPage;
      proxy.paths = [ "/api/status-page/*" ]; # public, no credentials
      icon = "uptime-kuma";
    };
    monitor.name = "Uptime Kuma";
  };
}
