{
  config,
  lib,
  pkgs,
  ...
}:
{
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
      auth_attempts = 5;
      block_auth_min = 15;
      clients = {
        persistent = [
          {
            blocked_services = {
              ids = [ ];
              schedule = {
                time_zone = "Local";
              };
            };
            filtering_enabled = false;
            ids = [ "192.168.0.50" ];
            ignore_querylog = false;
            ignore_statistics = false;
            name = "battleship";
            parental_enabled = false;
            safe_search = {
              bing = true;
              duckduckgo = true;
              ecosia = true;
              enabled = false;
              google = true;
              pixabay = true;
              yandex = true;
              youtube = true;
            };
            safebrowsing_enabled = false;
            tags = [ "device_pc" ];
            uid = "0199b204-f186-7bf6-8bfa-7bcfa934f5b4";
            upstreams = [ ];
            upstreams_cache_enabled = false;
            upstreams_cache_size = 0;
            use_global_blocked_services = true;
            use_global_settings = true;
          }
          {
            blocked_services = {
              ids = [ ];
              schedule = {
                time_zone = "Local";
              };
            };
            filtering_enabled = false;
            ids = [ "192.168.0.51" ];
            ignore_querylog = false;
            ignore_statistics = false;
            name = "pixel-7";
            parental_enabled = false;
            safe_search = {
              bing = true;
              duckduckgo = true;
              ecosia = true;
              enabled = false;
              google = true;
              pixabay = true;
              yandex = true;
              youtube = true;
            };
            safebrowsing_enabled = false;
            tags = [ "device_phone" ];
            uid = "0199b205-45a7-731d-94e7-3ef3db3175e4";
            upstreams = [ ];
            upstreams_cache_enabled = false;
            upstreams_cache_size = 0;
            use_global_blocked_services = true;
            use_global_settings = true;
          }
          {
            blocked_services = {
              ids = [ ];
              schedule = {
                time_zone = "Local";
              };
            };
            filtering_enabled = false;
            ids = [ "192.168.0.15" ];
            ignore_querylog = false;
            ignore_statistics = false;
            name = "shuttle-n150";
            parental_enabled = false;
            safe_search = {
              bing = true;
              duckduckgo = true;
              ecosia = true;
              enabled = false;
              google = true;
              pixabay = true;
              yandex = true;
              youtube = true;
            };
            safebrowsing_enabled = false;
            tags = [ ];
            uid = "019a1e5d-33b3-7bfc-9a25-9f73ab07635b";
            upstreams = [ ];
            upstreams_cache_enabled = false;
            upstreams_cache_size = 0;
            use_global_blocked_services = true;
            use_global_settings = true;
          }
        ];
        runtime_sources = {
          arp = true;
          dhcp = true;
          hosts = true;
          rdns = true;
          whois = true;
        };
      };
      dhcp = {
        dhcpv4 = {
          gateway_ip = "";
          icmp_timeout_msec = 1000;
          lease_duration = 86400;
          options = [ ];
          range_end = "";
          range_start = "";
          subnet_mask = "";
        };
        dhcpv6 = {
          lease_duration = 86400;
          ra_allow_slaac = false;
          ra_slaac_only = false;
          range_start = "";
        };
        enabled = false;
        interface_name = "";
        local_domain_name = "lan";
      };
      dns = {
        aaaa_disabled = false;
        allowed_clients = [ ];
        anonymize_client_ip = false;
        bind_hosts = [ "0.0.0.0" ];
        blocked_hosts = [
          "version.bind"
          "id.server"
          "hostname.bind"
        ];
        bogus_nxdomain = [ ];
        bootstrap_dns = [
          "9.9.9.10"
          "149.112.112.10"
          "2620:fe::10"
          "2620:fe::fe:10"
        ];
        bootstrap_prefer_ipv6 = false;
        cache_enabled = true;
        cache_optimistic = false;
        cache_optimistic_answer_ttl = "30s";
        cache_optimistic_max_age = "12h";
        cache_size = 4194304;
        cache_ttl_max = 0;
        cache_ttl_min = 0;
        disallowed_clients = [ ];
        dns64_prefixes = [ ];
        edns_client_subnet = {
          custom_ip = "";
          enabled = false;
          use_custom = false;
        };
        enable_dnssec = false;
        fallback_dns = [ ];
        fastest_timeout = "1s";
        handle_ddr = true;
        hostsfile_enabled = true;
        ipset = [ ];
        ipset_file = "";
        # The router (default gateway). Was 192.168.0.1, a subnet this box
        # isn't on, so every reverse lookup of a LAN IP timed out.
        local_ptr_upstreams = [ "192.168.1.254" ];
        max_goroutines = 300;
        pending_requests = {
          enabled = true;
        };
        port = 53;
        private_networks = [ ];
        # LAN-only resolver. With 20 qps per /24, the whole LAN (and every
        # service on this box) shared one budget; dropped queries fell back
        # to public DNS, which can't resolve *.mur, so Kuma saw ENOTFOUND.
        ratelimit = 0;
        ratelimit_subnet_len_ipv4 = 24;
        ratelimit_subnet_len_ipv6 = 56;
        ratelimit_whitelist = [ ];
        refuse_any = true;
        serve_http3 = false;
        serve_plain_dns = true;
        trusted_proxies = [
          "127.0.0.0/8"
          "::1/128"
        ];
        upstream_dns = [
          "https://dns10.quad9.net/dns-query"
          "https://cloudflare-dns.com/dns-query"
          "https://dns.google/dns-query"
        ];
        upstream_dns_file = "";
        upstream_mode = "load_balance";
        upstream_timeout = "10s";
        use_dns64 = false;
        use_http3_upstreams = false;
        use_private_ptr_resolvers = true;
      };
      filtering = {
        blocked_response_ttl = 10;
        blocked_services = {
          ids = [ ];
          schedule = {
            time_zone = "Local";
          };
        };
        blocking_ipv4 = "";
        blocking_ipv6 = "";
        blocking_mode = "default";
        cache_time = 30;
        filtering_enabled = true;
        filters_update_interval = 24;
        max_http_size = "256MB";
        parental_block_host = "family-block.dns.adguard.com";
        parental_cache_size = 1048576;
        parental_enabled = false;
        protection_disabled_until = null;
        protection_enabled = true;
        rewrites = [
          {
            answer = "192.168.1.10";
            domain = "*.mur.mattysgervais.com";
            enabled = true;
          }
          {
            answer = "192.168.1.10";
            domain = "*.mattysgervais.com";
            enabled = true;
          }
          {
            answer = "mattysgervais.com";
            domain = "www.mattysgervais.com";
            enabled = true;
          }
        ];
        rewrites_enabled = true;
        safe_fs_patterns = [ "/var/lib/private/AdGuardHome/userfilters/*" ];
        safe_search = {
          bing = true;
          duckduckgo = true;
          ecosia = true;
          enabled = false;
          google = true;
          pixabay = true;
          yandex = true;
          youtube = true;
        };
        safebrowsing_block_host = "standard-block.dns.adguard.com";
        safebrowsing_cache_size = 1048576;
        safebrowsing_enabled = false;
        safesearch_cache_size = 1048576;
      };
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
      http = {
        address = "0.0.0.0:3053";
        doh = {
          insecure_enabled = false;
          routes = [
            "GET /dns-query"
            "POST /dns-query"
            "GET /dns-query/{ClientID}"
            "POST /dns-query/{ClientID}"
          ];
        };
        pprof = {
          enabled = false;
          port = 6060;
        };
        session_ttl = "30d";
      };
      http_proxy = "";
      language = "";
      log = {
        compress = false;
        enabled = true;
        file = "";
        local_time = false;
        max_age = 3;
        max_backups = 0;
        max_size = 100;
        verbose = false;
      };
      os = {
        group = "";
        rlimit_nofile = 0;
        user = "";
      };
      querylog = {
        dir_path = "";
        enabled = true;
        file_enabled = true;
        ignored = [ ];
        ignored_enabled = false;
        interval = "90d";
        size_memory = 1000;
      };
      schema_version = 34;
      statistics = {
        dir_path = "";
        enabled = true;
        ignored = [ ];
        ignored_enabled = false;
        interval = "1d";
      };
      theme = "auto";
      tls = {
        certificate_chain = "";
        certificate_path = "";
        dnscrypt_config_file = "";
        enabled = false;
        force_https = false;
        port_dns_over_quic = 853;
        port_dns_over_tls = 853;
        port_dnscrypt = 0;
        port_https = 443;
        private_key = "";
        private_key_path = "";
        server_name = "";
        strict_sni_check = false;
      };
      user_rules = [ ];
      whitelist_filters = [ ];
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
    upstream = "127.0.0.1:3053";
    monitor.name = "AdGuard";
  };
}
