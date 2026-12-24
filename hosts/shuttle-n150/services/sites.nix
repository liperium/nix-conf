{ lib, config, ... }:
# `shuttle.sites`: each service declares the hostname(s) it is served on.
# Caddy builds its vhosts from this (caddy/default.nix) and Uptime Kuma its
# monitors (uptime-kuma/default.nix) and Homer its tiles and smart-card API
# proxy (homer/default.nix), so a site is declared once, next to
# the service it belongs to.
let
  inherit (lib) mkOption types;

  siteOpts =
    { name, config, ... }:
    {
      options = {
        host = mkOption {
          type = types.str;
          example = "jellyfin.mattysgervais.com";
          description = "Hostname Caddy serves and Kuma checks.";
        };

        exposure = mkOption {
          type = types.enum [
            "public"
            "internal"
          ];
          description = ''
            public: hosted for outside (behind Cloudflare); Kuma alerts on ntfy.
            internal: *.mur, LAN/WireGuard only; monitored without alerts.
          '';
        };

        upstream = mkOption {
          type = types.nullOr types.str;
          default = null;
          example = "127.0.0.1:8096";
          description = "reverse_proxy target; null for sites that serve files themselves.";
        };

        auth = mkOption {
          type = types.bool;
          default = false;
          description = "Put the site behind Authelia (forward_auth) for non-LAN clients.";
        };

        ssoGroups = mkOption {
          type = types.listOf types.str;
          default = [ ];
          example = [
            "admins"
            "family"
          ];
          description = ''
            Put the site behind Keycloak (through oauth2-proxy) for non-LAN
            clients; only members of these groups of the `home` realm get in.
          '';
        };

        cloudflareOnly = mkOption {
          type = types.bool;
          default = config.exposure == "public";
          defaultText = lib.literalExpression ''exposure == "public"'';
          description = "Reject requests that don't come through the Cloudflare proxy (or the LAN).";
        };

        dnsChallenge = mkOption {
          type = types.bool;
          default = config.exposure == "public";
          defaultText = lib.literalExpression ''exposure == "public"'';
          description = "Get the certificate with the Cloudflare DNS challenge.";
        };

        extraConfig = mkOption {
          type = types.lines;
          default = "";
          description = "Extra Caddyfile directives for this vhost.";
        };

        caddyConfig = mkOption {
          type = types.nullOr types.lines;
          default = null;
          description = "Full vhost body, replacing everything generated from the options above.";
        };

        homer = {
          enable = mkOption {
            type = types.bool;
            default = false;
            description = "Show this site as a tile on the Homer dashboard.";
          };
          name = mkOption {
            type = types.str;
            default = config.monitor.name;
            defaultText = lib.literalExpression "monitor.name";
            description = "Tile title.";
          };
          subtitle = mkOption {
            type = types.str;
            default = "";
          };
          icon = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "jellyfin";
            description = "Name of an icon in homarr-labs/dashboard-icons; sets logo.";
          };
          iconFormat = mkOption {
            type = types.enum [
              "svg"
              "png"
            ];
            default = "svg";
            description = "Which variant of `icon` to use; png only for icons without an svg.";
          };
          logo = mkOption {
            type = types.nullOr types.str;
            default =
              if config.homer.icon == null then
                null
              else
                "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/${config.homer.iconFormat}/${config.homer.icon}.${config.homer.iconFormat}";
            defaultText = lib.literalExpression "dashboard-icons url of `icon`";
          };
          faIcon = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "fas fa-hat-wizard";
            description = "Font Awesome icon, for sites with no dashboard icon (used when logo is null).";
          };
          tag = mkOption {
            type = types.nullOr types.str;
            default = if config.exposure == "public" then "public" else "lan";
            defaultText = lib.literalExpression ''if exposure == "public" then "public" else "lan"'';
            description = "Badge on the tile; shows where the site is reachable from.";
          };
          tagstyle = mkOption {
            type = types.nullOr types.str;
            default = if config.exposure == "public" then "is-warning" else "is-success";
            defaultText = lib.literalExpression ''if exposure == "public" then "is-warning" else "is-success"'';
          };
          type = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "Sonarr";
            description = ''
              Homer smart card (live stats on the tile). Its API calls go through
              `/proxy/<site name>` on the dashboard's own vhost (see `proxy`).
            '';
          };
          extra = mkOption {
            type = types.attrsOf types.anything;
            default = { };
            example = {
              slug = "shuttle";
            };
            description = "Extra fields for the tile (smart card settings).";
          };
          proxy = {
            paths = mkOption {
              type = types.listOf types.str;
              default = [ ];
              example = [ "/api/v3/health" ];
              description = ''
                API paths (Caddy path matchers) the smart card may GET through the
                dashboard. Anything else is refused, so the injected credentials
                only ever reach these read-only endpoints.
              '';
            };
            headers = mkOption {
              type = types.attrsOf types.str;
              default = { };
              example = {
                X-Api-Key = "{env.SONARR_API_KEY}";
              };
              description = ''
                Headers Caddy sets on proxied calls; API keys come from
                homer.env (sops) as {env.*} placeholders, so they never reach
                the browser or the Nix store.
              '';
            };
            upstream = mkOption {
              type = types.nullOr types.str;
              default = config.upstream;
              defaultText = lib.literalExpression "upstream";
            };
          };
          group = mkOption {
            type = types.str;
            default = "";
            description = "Homer section; must be one of those declared in homer/default.nix.";
          };
          order = mkOption {
            type = types.int;
            default = 100;
            description = "Position within the group (ascending, ties by name).";
          };
          url = mkOption {
            type = types.str;
            default = "https://${config.host}";
            defaultText = lib.literalExpression ''"https://''${host}"'';
          };
          target = mkOption {
            type = types.str;
            default = "_blank";
          };
        };

        monitor = {
          enable = mkOption {
            type = types.bool;
            default = true;
            description = "Check this site from Uptime Kuma.";
          };
          name = mkOption {
            type = types.str;
            default = name;
            description = "Monitor name in Uptime Kuma (monitors are matched by it).";
          };
          acceptedStatusCodes = mkOption {
            type = types.listOf types.str;
            # Auth walls answer 401/403 or redirect; still means it's up.
            default = [ "200-499" ];
          };
          expiryNotification = mkOption {
            type = types.bool;
            default = true;
            description = "Warn before the TLS certificate expires.";
          };
        };
      };
    };
in
{
  options.shuttle.sites = mkOption {
    type = types.attrsOf (types.submodule siteOpts);
    default = { };
    description = "Sites served by Caddy on this host.";
  };

  config.assertions =
    let
      hosts = lib.mapAttrsToList (_: s: s.host) config.shuttle.sites;
      monitors = map (s: s.monitor.name) (
        lib.filter (s: s.monitor.enable) (lib.attrValues config.shuttle.sites)
      );
      dupes = l: lib.unique (lib.filter (x: lib.count (y: y == x) l > 1) l);
    in
    [
      {
        assertion = lib.all (s: s.homer.proxy.paths == [ ] || s.homer.proxy.upstream != null) (
          lib.attrValues config.shuttle.sites
        );
        message = "shuttle.sites: homer.proxy.paths needs an upstream (set homer.proxy.upstream).";
      }
      {
        assertion = lib.all (s: !(s.auth && s.ssoGroups != [ ])) (lib.attrValues config.shuttle.sites);
        message = "shuttle.sites: use either auth (Authelia) or ssoGroups (Keycloak), not both.";
      }
      {
        assertion = dupes hosts == [ ];
        message = "shuttle.sites: host declared twice: ${toString (dupes hosts)}";
      }
      {
        assertion = dupes monitors == [ ];
        message = "shuttle.sites: monitor name used twice: ${toString (dupes monitors)}";
      }
    ];
}
