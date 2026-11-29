{ pkgs, lib, inputs, config, ... }:
# Vhosts come from `shuttle.sites` (see ../sites.nix), declared by each
# service. Only the shared snippets and the *.mur catch-all live here.
let
  caddyPkgs = import inputs.nixpkgs-caddy {
    inherit (pkgs.stdenv.hostPlatform) system;
    inherit (pkgs) config;
  };

  net = config.shuttle.network;
  internalRanges = lib.concatStringsSep " " net.internalRanges;

  vhostBody =
    site:
    lib.optionalString (site.exposure == "internal") "import internal_only\n"
    + (if site.caddyConfig != null then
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
      ));
in
{
  networking.firewall.allowedTCPPorts = [ 80 443 ];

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
        @disallowed not remote_ip ${net.lanSubnet} 173.245.48.0/20 103.21.244.0/22 103.22.200.0/22 103.31.4.0/22 141.101.64.0/18 108.162.192.0/18 190.93.240.0/20 188.114.96.0/20 197.234.240.0/22 198.41.128.0/17 162.158.0.0/15 104.16.0.0/13 104.24.0.0/14 172.64.0.0/13 131.0.72.0/22
        respond @disallowed "Access denied - not using cloudflare proxy" 403
      }

      (authelia) {
        @needs_auth not remote_ip ${net.lanSubnet}
        forward_auth @needs_auth 127.0.0.1:9091 {
          uri /api/authz/forward-auth
          copy_headers Remote-User Remote-Groups Remote-Email Remote-Name
        }
      }

      # LAN/WireGuard only. Imported by every internal site (see vhostBody);
      # named vhosts don't inherit the catch-all below, so each needs it.
      (internal_only) {
        @not_internal not remote_ip ${internalRanges}
        respond @not_internal "Access denied - internal" 403
      }

      # Catch-all for internal subdomains without a site of their own.
      *.mur.mattysgervais.com {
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

  sops.secrets."caddy.env" = {
    sopsFile = ../../../../modules/secrets/caddy.env;
    format = "dotenv";
    owner = "caddy";
  };
}
