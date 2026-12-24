{
  pkgs,
  lib,
  inputs,
  config,
  ...
}:
# Vhosts come from `shuttle.sites` (see ../sites.nix), declared by each
# service. Only the shared snippets and the *.mur catch-all live here.
let
  caddyPkgs = import inputs.nixpkgs-caddy {
    inherit (pkgs.stdenv.hostPlatform) system;
    # Not all of pkgs.config: options from the newer main nixpkgs (e.g. rewriteURL)
    # fail type-checking in this older pin.
    config.allowUnfree = pkgs.config.allowUnfree;
  };

  net = config.shuttle.network;
  internalRanges = lib.concatStringsSep " " net.internalRanges;

  vhostBody =
    site:
    "import access_log\n"
    + lib.optionalString (site.exposure == "internal") "import internal_only\n"
    + (
      if site.caddyConfig != null then
        site.caddyConfig
      else
        lib.concatStringsSep "\n" (
          lib.optional site.cloudflareOnly "import cloudflare_security"
          ++ lib.optional (site.ssoGroups != null) "import sso ${lib.concatStringsSep "," site.ssoGroups}"
          ++ lib.optional (site.upstream != null) ''
            reverse_proxy ${site.upstream} {
              # Only the verified address: visitors can send this header themselves.
              header_up X-Forwarded-For {client_ip}
            }''
          ++ lib.optional (site.extraConfig != "") site.extraConfig
          ++ lib.optional site.dnsChallenge ''
            tls {
              dns cloudflare {env.CF_API_TOKEN}
            }''
        )
    );
in
{
  networking.firewall.allowedTCPPorts = [
    80
    443
  ];

  services.caddy = {
    enable = true;
    package = caddyPkgs.caddy.withPlugins {
      plugins = [ "github.com/caddy-dns/cloudflare@v0.2.1" ];
      hash = "sha256-Rk4bSro/zhJ39+Ai3umn1RKRv8CZpKSnzJub8MgBUjs=";
    };
    environmentFile = "/run/secrets/caddy.env";
    email = "admin@mattysgervais.com";
    # Caddy's default (INFO) rather than the module's ERROR.
    logFormat = lib.mkForce "level INFO";

    # Behind Cloudflare the connection comes from its proxy: take the visitor's
    # address from its header, trusted from its ranges only. This sets client_ip;
    # remote_ip (used by the access rules below) stays the connecting address.
    globalConfig = ''
      servers {
        trusted_proxies static ${lib.concatStringsSep " " net.cloudflareRanges}
        client_ip_headers Cf-Connecting-Ip
      }
    '';

    extraConfig = ''
      # One JSON access log for all sites; fail2ban and Vector (../monitoring) read it.
      (access_log) {
        log {
          output file /var/log/caddy/access.log {
            mode 0640
          }
          format json
        }
      }

      (cloudflare_security) {
        @disallowed not remote_ip ${net.lanSubnet} ${net.wgSubnet} ${lib.concatStringsSep " " net.cloudflareRanges}
        respond @disallowed "Access denied - not using cloudflare proxy" 403
      }

      # Keycloak login through oauth2-proxy. Argument: allowed groups (a,b).
      (sso) {
        handle /oauth2/* {
          reverse_proxy 127.0.0.1:4180
        }
        @needs_sso {
          not remote_ip ${net.lanSubnet}
          not path /oauth2/*
        }
        forward_auth @needs_sso 127.0.0.1:4180 {
          uri /oauth2/auth?allowed_groups={args[0]}

          @login status 401
          handle_response @login {
            redir * /oauth2/start?rd={http.request.uri_escaped}
          }
          @wrong_group status 403
          handle_response @wrong_group {
            respond "Your account doesn't have access to this site." 403
          }
        }
      }

      # LAN/WireGuard only. Imported by every internal site (see vhostBody);
      # named vhosts don't inherit the catch-all below, so each needs it.
      # In a `handle`, not a bare `respond`: Caddy runs handle blocks before
      # respond, so a site built from handle blocks (homer) would never reach
      # a bare respond and be served to anyone.
      (internal_only) {
        @not_internal not remote_ip ${internalRanges}
        handle @not_internal {
          respond "Access denied - internal" 403
        }
      }

      # Catch-all for internal subdomains without a site of their own.
      *.mur.mattysgervais.com {
        import access_log
        import internal_only

        tls {
          dns cloudflare {env.CF_API_TOKEN}
        }
        respond "Subdomain doesn't exist" 404
      }
    '';

    virtualHosts = lib.mapAttrs' (
      _: site:
      lib.nameValuePair site.host {
        extraConfig = vhostBody site;
        logFormat = null; # no per-site access log files
      }
    ) config.shuttle.sites;
  };

  # `mode` above only applies to new files. Created here too: fail2ban refuses to
  # start without it (new install).
  systemd.tmpfiles.rules = [
    "d /var/log/caddy 0755 caddy caddy"
    "f /var/log/caddy/access.log 0640 caddy caddy"
    "z /var/log/caddy/access.log 0640 caddy caddy"
  ];

  sops.secrets."caddy.env" = {
    sopsFile = ../../../../modules/secrets/caddy.env;
    format = "dotenv";
    owner = "caddy";
  };
}
