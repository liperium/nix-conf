{ pkgs, config, lib, ... }:
let
  # Sections, in display order. Tiles come from `shuttle.sites.*.homer`
  # (../sites.nix); a site's `homer.group` names one of these.
  groups = [
    { name = "Public"; icon = "fas fa-globe"; }
    { name = "Arr*"; icon = "fas fa-video"; }
    { name = "System"; icon = "fas fa-server"; }
  ];

  # Tiles that aren't a site declared on this host, per group name, shown
  # after the site tiles. (None right now.)
  extraItems = { };

  siteItems =
    group:
    map (s: lib.filterAttrs (_: v: v != null) { inherit (s.homer) name subtitle logo tag url target; }) (
      lib.sortOn (s: [ s.homer.order s.homer.name ]) (
        lib.filter (s: s.homer.enable && s.homer.group == group) (lib.attrValues config.shuttle.sites)
      )
    );

  homerData = {
    title = "Dashboard";
    subtitle = "mattysgervais.com";
    logo = "logo.png";

    header = true;
    footer = "<p>mattysgervais.com</p>";

    theme = "default";
    defaults.colorTheme = "dark";
    links = [
      {
        name = "GitHub";
        icon = "fab fa-github";
        url = "https://github.com";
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
in
{
  # Create symlinks for Caddy to serve homer
  systemd.tmpfiles.rules = [
    "L+ /var/lib/homer - - - - ${pkgs.homer}"
    "L+ /var/lib/homer-config.yml - - - - ${homerConfig}"
  ];

  shuttle.sites.homer = {
    host = "homepage.mur.mattysgervais.com";
    exposure = "internal";
    caddyConfig = ''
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
}
