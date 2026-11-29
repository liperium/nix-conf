{ pkgs, lib, inputs, config, ... }:
# Vhosts come from `shuttle.sites` (see ../sites.nix), declared by each
# service. Only the shared snippets and the *.mur catch-all live here.
let
  caddyPkgs = import inputs.nixpkgs-caddy {
    inherit (pkgs.stdenv.hostPlatform) system;
    inherit (pkgs) config;
  };

  vhostBody =
    site:
    if site.caddyConfig != null then
      site.caddyConfig
    else
      lib.concatStringsSep "\n" (
        lib.optional site.cloudflareOnly "import cloudflare_security"
        ++ lib.optional site.auth "import authelia"
        ++ lib.optional (site.upstream != null) "reverse_proxy ${site.upstream}"
        ++ lib.optional (site.extraConfig != "") site.extraConfig
        ++ lib.optional site.dnsChallenge ''
          tls {
            dns cloudflare {env.CF_API_TOKEN}
          }''
      );
in
{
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

    extraConfig = ''
      (cloudflare_security) {
        @disallowed not remote_ip 192.168.1.0/24 173.245.48.0/20 103.21.244.0/22 103.22.200.0/22 103.31.4.0/22 141.101.64.0/18 108.162.192.0/18 190.93.240.0/20 188.114.96.0/20 197.234.240.0/22 198.41.128.0/17 162.158.0.0/15 104.16.0.0/13 104.24.0.0/14 172.64.0.0/13 131.0.72.0/22
        respond @disallowed "Access denied - not using cloudflare proxy" 403
      }

      (authelia) {
        @needs_auth not remote_ip 192.168.1.0/24
        forward_auth @needs_auth 127.0.0.1:9091 {
          uri /api/authz/forward-auth
          copy_headers Remote-User Remote-Groups Remote-Email Remote-Name
        }
      }

      # Catch-all for internal subdomains without a site of their own. Named
      # *.mur vhosts take precedence and do NOT inherit this IP check.
      *.mur.mattysgervais.com {
        @disallowed not remote_ip 192.168.0.0/16 10.100.0.0/24 10.0.0.0/24
        respond @disallowed "Access denied - internal" 403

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

  # Vhosts with nothing behind them in this repo; kept so behaviour doesn't
  # change. TODO: remove, or add the service they're meant for.
  shuttle.sites = {
    fusion = {
      host = "fusion.mattysgervais.com";
      exposure = "public";
      upstream = "127.0.0.1:3041"; # nothing listens here (502)
      monitor.enable = false;
    };
    lidarr = {
      host = "lidarr.mur.mattysgervais.com";
      exposure = "internal";
      upstream = "127.0.0.1:8686"; # no lidarr service defined
      monitor.enable = false;
    };
  };

  sops.secrets."caddy.env" = {
    sopsFile = ../../../../modules/secrets/caddy.env;
    format = "dotenv";
    owner = "caddy";
  };
}
