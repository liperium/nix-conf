{ config, pkgs, ... }:
# Metrics, logs and the Grafana dashboard that shows them.
#
#   node_exporter (host), cAdvisor (per service/container) -> VictoriaMetrics
#   systemd journal (services and containers)              -> VictoriaLogs
#
# The Victoria* databases rather than Prometheus + Loki: they need less RAM,
# which is what this box is short of (see ../../memory.nix). Everything listens
# on localhost; only Grafana is served, by Caddy.
#
# Login: Keycloak, for the `admins` group only. Fallback for when Keycloak is
# down: `admin`, password in modules/secrets/grafana.env. It is only read when
# Grafana creates its database; change it later with `grafana cli`.
let
  listen = "127.0.0.1";
  ports = {
    grafana = 3020;
    metrics = 8428;
    logs = 9428;
    node = 9100;
    cadvisor = 9338;
  };
  addr = name: "${listen}:${toString ports.${name}}";
  host = "grafana.mur.mattysgervais.com";
  keycloak = "https://id.mattysgervais.com/realms/home/protocol/openid-connect";

  scrape = job: {
    job_name = job;
    static_configs = [
      {
        targets = [ (addr job) ];
        labels.host = config.networking.hostName;
      }
    ];
  };
in
{
  imports = [ ./visitors.nix ];

  # ---- Metrics ----
  services.prometheus.exporters.node = {
    enable = true;
    listenAddress = listen;
    port = ports.node;
    enabledCollectors = [ "systemd" ]; # failed units
  };

  services.cadvisor = {
    enable = true;
    listenAddress = listen;
    port = ports.cadvisor;
    extraOptions = [
      "-housekeeping_interval=30s"
      "-store_container_labels=false"
      # Only what the dashboard uses; the rest is most of cAdvisor's cost.
      "-enable_metrics=cpu,memory"
    ];
  };

  services.victoriametrics = {
    enable = true;
    listenAddress = addr "metrics";
    retentionPeriod = "90d";
    extraOptions = [
      "-memory.allowedBytes=128MB"
      "-storage.minFreeDiskSpaceBytes=10GB" # goes read-only instead of filling /
    ];
    prometheusConfig = {
      global.scrape_interval = "30s";
      scrape_configs = [
        (scrape "node")
        (
          scrape "cadvisor"
          // {
            # One `service` label: the container name, or the systemd unit.
            metric_relabel_configs = [
              {
                # Only the `docker run` client; the container has its own entry.
                source_labels = [ "id" ];
                regex = "/system\\.slice/docker-.+\\.service";
                action = "drop";
              }
              {
                source_labels = [ "id" ];
                regex = "/system\\.slice/(?:.+/)?([^/]+)\\.service";
                target_label = "service";
              }
              {
                source_labels = [ "name" ];
                regex = "(.+)";
                target_label = "service";
              }
              {
                source_labels = [ "service" ];
                regex = ".+";
                action = "keep";
              }
              {
                regex = "id|name|image";
                action = "labeldrop";
              }
            ];
          }
        )
      ];
    };
  };

  # ---- Logs ----
  services.victorialogs = {
    enable = true;
    listenAddress = addr "logs";
    extraOptions = [
      "-retentionPeriod=30d"
      "-retention.maxDiskSpaceUsageBytes=10GB"
      "-storage.minFreeDiskSpaceBytes=10GB"
      "-memory.allowedBytes=128MB"
    ];
  };

  # Containers are included: their output goes to the journal through their unit.
  services.journald.upload = {
    enable = true;
    settings.Upload.URL = "http://${addr "logs"}/insert/journald";
  };

  # ---- Grafana ----
  services.grafana = {
    enable = true;
    declarativePlugins = with pkgs.grafanaPlugins; [
      prometheus # no longer part of Grafana itself
      victoriametrics-logs-datasource
    ];
    settings = {
      server = {
        http_addr = listen;
        http_port = ports.grafana;
        domain = host;
        root_url = "https://${host}/";
      };
      # GF_SECURITY_ADMIN_PASSWORD comes from the same file.
      security.secret_key = "$__env{GRAFANA_SECRET_KEY}";
      security.cookie_secure = true;
      users.default_theme = "dark";
      "auth.generic_oauth" = {
        enabled = true;
        name = "Keycloak";
        client_id = "grafana"; # secret: grafana-oidc.env
        scopes = "openid email profile";
        auth_url = "${keycloak}/auth";
        token_url = "${keycloak}/token";
        api_url = "${keycloak}/userinfo";
        use_pkce = true;
        login_attribute_path = "preferred_username";
        # Members of `admins` are full admins; strict refuses everyone else.
        # `groups` comes from a mapper on the Keycloak client.
        role_attribute_path = "contains(groups[*], 'admins') && 'GrafanaAdmin'";
        role_attribute_strict = true;
        allow_assign_grafana_admin = true;
      };
      log.level = "warn"; # info logs every query, into the logs it shows
      dashboards.default_home_dashboard_path = "${./dashboards/shuttle.json}";
      analytics = {
        reporting_enabled = false;
        check_for_updates = false;
        check_for_plugin_updates = false;
      };
    };
    provision = {
      enable = true;
      datasources.settings = {
        apiVersion = 1;
        prune = true;
        datasources = [
          {
            name = "Metrics";
            uid = "metrics"; # the dashboard refers to these uids
            type = "prometheus";
            url = "http://${addr "metrics"}";
            isDefault = true;
            jsonData.timeInterval = "30s";
          }
          {
            name = "Logs";
            uid = "logs";
            type = "victoriametrics-logs-datasource";
            url = "http://${addr "logs"}";
          }
        ];
      };
      # Read-only in the UI: edit dashboards/shuttle.json (Export > JSON), or "Save as" a copy.
      dashboards.settings.providers = [
        {
          name = "nix-conf";
          options.path = ./dashboards;
        }
      ];
    };
  };
  sops.secrets."grafana.env" = {
    sopsFile = ../../../../modules/secrets/grafana.env;
    format = "dotenv";
  };

  systemd.services = {
    systemd-journal-upload = {
      after = [ "victorialogs.service" ];
      wants = [ "victorialogs.service" ];
      startLimitIntervalSec = 0; # keep retrying while VictoriaLogs is down
    };
    # Monitoring must never be what runs the server out of memory.
    grafana.serviceConfig = {
      EnvironmentFile = [
        config.sops.secrets."grafana.env".path
        config.sops.secrets."grafana-oidc.env".path
      ];
      MemoryMax = "768M";
    };
    victoriametrics.serviceConfig.MemoryMax = "384M";
    victorialogs.serviceConfig.MemoryMax = "384M";
    cadvisor.serviceConfig.MemoryMax = "256M";
  };

  # GF_AUTH_GENERIC_OAUTH_CLIENT_SECRET, same value as in the Keycloak client.
  sops.secrets."grafana-oidc.env" = {
    sopsFile = ../../../../modules/secrets/grafana-oidc.env;
    format = "dotenv";
    restartUnits = [ "grafana.service" ];
  };

  # History only; dashboard and data sources are declared here.
  shuttle.backup.exclude = map (d: "/var/lib/private/${d}") [
    config.services.victoriametrics.stateDir
    config.services.victorialogs.stateDir
    "systemd/journal-upload"
  ];

  shuttle.sites.grafana = {
    inherit host;
    exposure = "internal";
    upstream = addr "grafana";
    homer = {
      enable = true;
      group = "Infra";
      order = 31; # next to Uptime Kuma
      subtitle = "Metrics & logs";
      icon = "grafana";
    };
    monitor.name = "Grafana";
  };
}
