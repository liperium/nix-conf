{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Fields AdGuard would otherwise default differently for persistent clients
  # (it defaults them to false, i.e. per-client settings + no safe-search engines).
  clientDefaults = {
    use_global_settings = true;
    use_global_blocked_services = true;
    safe_search = lib.genAttrs [
      "bing"
      "duckduckgo"
      "ecosia"
      "google"
      "pixabay"
      "yandex"
      "youtube"
    ] (_: true);
  };
in
{
  # Declared in nix-conf; only history (queries, stats) is left on disk, not backed up.
  shuttle.backup.exclude = [ "/var/lib/private/AdGuardHome" ];

  # Fully declarative: the YAML in /var/lib/AdGuardHome is regenerated from
  # this on every start, so changes made in the web UI are lost on restart.
  networking.firewall = {
    allowedTCPPorts = [ 53 3053 ]; # DNS, web UI
    allowedUDPPorts = [ 53 ];
  };

  services.adguardhome = {
    enable = true;
    port = 3053;
    mutableSettings = false;
    settings = {
      schema_version = 34;

      http.address = "0.0.0.0:3053";

      dns = {
        bind_hosts = [ "0.0.0.0" ];
        upstream_dns = [
          "https://dns10.quad9.net/dns-query"
          "https://cloudflare-dns.com/dns-query"
          "https://dns.google/dns-query"
        ];
        blocked_hosts = [
          "version.bind"
          "id.server"
          "hostname.bind"
        ];
        enable_dnssec = false;
        # Required by the NixOS module when mutableSettings = false.
        bootstrap_dns = [
          "9.9.9.10"
          "149.112.112.10"
          "2620:fe::10"
          "2620:fe::fe:10"
        ];
        # The router (default gateway). Was 192.168.0.1, a subnet this box
        # isn't on, so every reverse lookup of a LAN IP timed out.
        local_ptr_upstreams = [ "192.168.1.254" ];
        # LAN-only resolver. With 20 qps per /24, the whole LAN (and every
        # service on this box) shared one budget; dropped queries fell back
        # to public DNS, which can't resolve *.mur, so Kuma saw ENOTFOUND.
        ratelimit = 0;
      };

      filtering.rewrites = [
        {
          answer = config.shuttle.network.serverIp;
          domain = "*.mur.mattysgervais.com";
          enabled = true;
        }
        {
          answer = config.shuttle.network.serverIp;
          domain = "*.mattysgervais.com";
          enabled = true;
        }
        {
          answer = "mattysgervais.com";
          domain = "www.mattysgervais.com";
          enabled = true;
        }
      ];

      filters = [
        {
          enabled = true;
          id = 1;
          name = "AdGuard DNS filter";
          url = "https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt";
        }
        {
          enabled = false;
          id = 2;
          name = "AdAway Default Blocklist";
          url = "https://adguardteam.github.io/HostlistsRegistry/assets/filter_2.txt";
        }
        {
          enabled = true;
          id = 1759628248;
          name = "Hagezi Multi Pro";
          url = "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/pro.txt";
        }
      ];

      filtering.safe_fs_patterns = [ "/var/lib/private/AdGuardHome/userfilters/*" ];

      querylog.interval = "90d";
      statistics.interval = "1d";

      # Stale 192.168.0.x IPs, kept as they were.
      clients.persistent = map (c: clientDefaults // c) [
        {
          name = "battleship";
          ids = [ "192.168.0.50" ];
          tags = [ "device_pc" ];
          uid = "0199b204-f186-7bf6-8bfa-7bcfa934f5b4";
        }
        {
          name = "pixel-7";
          ids = [ "192.168.0.51" ];
          tags = [ "device_phone" ];
          uid = "0199b205-45a7-731d-94e7-3ef3db3175e4";
        }
        {
          name = "shuttle-n150";
          ids = [ "192.168.0.15" ];
          uid = "019a1e5d-33b3-7bfc-9a25-9f73ab07635b";
        }
      ];
    };
  };

  # The web UI login hash lives in sops (this repo is public); splice it into
  # the generated config after the module copies it into place.
  sops.secrets."adguard/password_hash" = {
    sopsFile = ../../../../modules/secrets/adguard.yaml;
    key = "password_hash";
  };
  systemd.services.adguardhome = {
    serviceConfig.LoadCredential = [
      "password_hash:${config.sops.secrets."adguard/password_hash".path}"
    ];
    # No `yq -i`: it chowns its temp file (fchownat), which the unit's
    # SystemCallFilter=~@privileged kills with SIGSYS. Write + rename instead.
    preStart = lib.mkAfter ''
      cfg="$STATE_DIRECTORY/AdGuardHome.yaml"
      HASH="$(cat "$CREDENTIALS_DIRECTORY/password_hash")" \
        ${lib.getExe pkgs.yq-go} '.users = [{"name": "admin", "password": strenv(HASH)}]' \
        "$cfg" > "$cfg.tmp"
      chmod 600 "$cfg.tmp"
      mv -f "$cfg.tmp" "$cfg"
    '';
  };

  shuttle.sites.adguardhome = {
    host = "adguard.mur.mattysgervais.com";
    exposure = "internal";
    upstream = "127.0.0.1:${toString config.services.adguardhome.port}";
    homer = {
      enable = true;
      group = "System";
      order = 10;
      subtitle = "DNS";
      icon = "adguard-home";
      tag = "network";
    };
    monitor.name = "AdGuard";
  };
}
