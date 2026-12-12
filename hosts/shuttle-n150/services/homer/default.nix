{
  pkgs,
  config,
  lib,
  ...
}:
let
  # Sections, in display order. Tiles come from `shuttle.sites.*.homer`
  # (../sites.nix); a site's `homer.group` names one of these.
  groups = [
    {
      name = "Media";
      icon = "fas fa-photo-film";
    }
    {
      name = "Cloud & Tools";
      icon = "fas fa-toolbox";
    }
    {
      name = "Downloads";
      icon = "fas fa-download";
    }
    {
      name = "Infra";
      icon = "fas fa-server";
    }
  ];

  # Tiles that aren't a site declared on this host, per group name, shown
  # after the site tiles. (None right now.)
  extraItems = { };

  sites = lib.mapAttrsToList (name: s: s // { inherit name; }) config.shuttle.sites;
  tiles = lib.filter (s: s.homer.enable) sites;
  proxied = lib.filter (s: s.homer.proxy.paths != [ ]) tiles;

  # Smart cards call their API at `endpoint`; proxied ones go through this
  # vhost, which adds the credentials (see proxyRoutes).
  toItem =
    s:
    let
      h = s.homer;
    in
    lib.filterAttrs (_: v: v != null) (
      {
        inherit (h)
          name
          subtitle
          logo
          tag
          tagstyle
          url
          target
          type
          ;
        icon = if h.logo == null then h.faIcon else null;
      }
      // lib.optionalAttrs (h.proxy.paths != [ ]) {
        endpoint = "/proxy/${s.name}";
      }
      # Cards bail out or send "undefined" without a key; Caddy strips or
      # overwrites this placeholder with the real one.
      // lib.optionalAttrs (h.proxy.headers != { }) { apikey = "via-proxy"; }
      // h.extra
    );

  siteItems =
    group:
    map toItem (
      lib.sortOn (s: [
        s.homer.order
        s.homer.name
      ]) (lib.filter (s: s.homer.group == group) tiles)
    );

  # Catppuccin, like the rest of the setup: Mocha for dark, Latte for light,
  # mauve accent.
  colors = {
    dark = {
      highlight-primary = "#11111b";
      highlight-secondary = "#181825";
      highlight-hover = "#313244";
      background = "#1e1e2e";
      card-background = "#313244";
      text = "#cdd6f4";
      text-header = "#cba6f7";
      text-title = "#cdd6f4";
      text-subtitle = "#a6adc8";
      card-shadow = "rgba(0, 0, 0, 0.4)";
      link = "#cba6f7";
      link-hover = "#f5c2e7";
      background-image = "";
    };
    light = {
      highlight-primary = "#dce0e8";
      highlight-secondary = "#e6e9ef";
      highlight-hover = "#ccd0da";
      background = "#eff1f5";
      card-background = "#ffffff";
      text = "#4c4f69";
      text-header = "#8839ef";
      text-title = "#4c4f69";
      text-subtitle = "#6c6f85";
      card-shadow = "rgba(76, 79, 105, 0.15)";
      link = "#8839ef";
      link-hover = "#ea76cb";
      background-image = "";
    };
  };

  kumaStatusPage = "https://${config.shuttle.sites.uptime-kuma.host}/status/${config.shuttle.kumaStatusPage}";

  homerData = {
    title = "Shuttle";
    subtitle = "mattysgervais.com";
    logo = "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/nixos.svg";

    header = true;
    footer = ''<p><span class="tag is-warning">public</span> reachable from outside · <span class="tag is-success">lan</span> LAN/WireGuard only · generated from <a href="https://github.com/liperium/nix-conf">nix-conf</a></p>'';

    theme = "default";
    inherit colors;
    defaults = {
      colorTheme = "auto";
      layout = "columns";
    };
    connectivityCheck = true;

    links = [
      {
        name = "Status";
        icon = "fas fa-heart-pulse";
        url = kumaStatusPage;
        target = "_blank";
      }
      {
        name = "nix-conf";
        icon = "fab fa-github";
        url = "https://github.com/liperium/nix-conf";
        target = "_blank";
      }
      {
        name = "Cloudflare";
        icon = "fab fa-cloudflare";
        url = "https://dash.cloudflare.com";
        target = "_blank";
      }
      {
        name = "Router";
        icon = "fas fa-wifi";
        url = "http://192.168.1.254";
        target = "_blank";
      }
      {
        name = "Alerts";
        icon = "fas fa-bell";
        url = "https://ntfy.sh/${config.shuttle.ntfyTopic}";
        target = "_blank";
      }
    ];

    services = map (g: {
      inherit (g) name icon;
      items = siteItems g.name ++ (extraItems.${g.name} or [ ]);
    }) groups;
  };

  # JSON is valid YAML.
  homerConfig = pkgs.writeText "config.yml" (builtins.toJSON homerData);

  # Caddyfile string literal.
  quote = s: ''"${lib.escape [ "\\" "\"" ] s}"'';

  # /proxy/<site>/<path> -> the site's upstream, GET only and only for the
  # declared paths, with the API credentials added here so they never reach
  # the browser. The arr cards put `?apikey=` in the URL; drop it so the
  # header is used.
  proxyRoute =
    s:
    let
      m = "proxy_${lib.replaceStrings [ "-" ] [ "_" ] s.name}";
      p = s.homer.proxy;
    in
    ''
      @${m} {
        method GET
        path ${lib.concatMapStringsSep " " (x: "/proxy/${s.name}${x}") p.paths}
      }
      handle @${m} {
        uri strip_prefix /proxy/${s.name}
        uri query -apikey
        reverse_proxy ${p.upstream} {
          header_up Host ${s.host}
          # Apps that trust Caddy as a proxy (Nextcloud) read the host from
          # here; Caddy would send the dashboard's, which they don't trust.
          header_up X-Forwarded-Host ${s.host}
          header_up -Cookie
      ${lib.concatStrings (lib.mapAttrsToList (k: v: "    header_up ${k} ${quote v}\n") p.headers)}  }
      }
    '';
in
{
  options.shuttle.kumaStatusPage = lib.mkOption {
    type = lib.types.str;
    default = "shuttle";
    description = "Slug of the Uptime Kuma status page the dashboard shows.";
  };

  config = {
    # Create symlinks for Caddy to serve homer
    systemd.tmpfiles.rules = [
      "L+ /var/lib/homer - - - - ${pkgs.homer}"
      "L+ /var/lib/homer-config.yml - - - - ${homerConfig}"
    ];

    # API keys for the smart cards, as {env.*} placeholders in proxy headers.
    sops.secrets."homer.env" = {
      sopsFile = ../../../../modules/secrets/homer.env;
      format = "dotenv";
      owner = "caddy";
    };
    systemd.services.caddy.serviceConfig.EnvironmentFile = [ config.sops.secrets."homer.env".path ];

    assertions = map (s: {
      assertion = lib.elem s.homer.group (map (g: g.name) groups);
      message = "shuttle.sites.${s.name}.homer.group: '${s.homer.group}' isn't a group in homer/default.nix";
    }) tiles;

    shuttle.sites.homer = {
      host = "homepage.mur.mattysgervais.com";
      exposure = "internal";
      caddyConfig = ''
        ${lib.concatMapStrings proxyRoute proxied}
        handle /assets/config.yml {
          root * /var/lib
          rewrite * /homer-config.yml
          file_server
        }
        handle {
          root * /var/lib/homer
          file_server
        }
      '';
      monitor.enable = false;
    };
  };
}
