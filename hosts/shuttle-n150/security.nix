{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Edit in ../network.nix when the LAN changes; every rule below picks it up.
  inherit (config.shuttle.network) lanSubnet wgSubnet cloudflareRanges;

  # Public sites nobody has a reason to contact directly.
  notDirect = map (s: s.host) (
    lib.filter (s: s.cloudflareOnly) (lib.attrValues config.shuttle.sites)
  );

  # Home's own public address: our devices that skip the local DNS, and Uptime
  # Kuma, come back in through Cloudflare with it. It changes, so ask a public
  # resolver for a name ddclient keeps pointed at it (Nextcloud isn't proxied).
  isHome = pkgs.writeShellScript "fail2ban-is-home" ''
    ${lib.getExe' pkgs.dig "dig"} +short +time=2 +tries=2 @1.1.1.1 A ${config.shuttle.sites.nextcloud.host} \
      | ${lib.getExe pkgs.gnugrep} -qxF -- "$1"
  '';
in
{
  # Security
  networking.firewall = {
    enable = true;
    # Other ports are opened by the service that needs them (caddy, adguardhome,
    # unifi, wireguard, pufferpanel, ...).
    allowedTCPPorts = [ 22 ]; # SSH
    # Trust any packet from LAN regardless of iface (WiFi, Ethernet, future renames).
    extraInputRules = ''
      ip saddr ${lanSubnet} accept
    '';
  };

  services.fail2ban = {
    enable = true;
    maxretry = 5;
    bantime = "1h";
    bantime-increment = {
      enable = true; # repeat offenders get longer bans
      maxtime = "168h"; # cap at 1 week
      factor = "4";
    };
  };
  # Filter for Caddy's JSON access log (/var/log/caddy/access.log, see
  # services/caddy). remote_ip is the TCP peer, i.e. what iptables can ban;
  # for Cloudflare-proxied sites that's a Cloudflare edge, hence ignoreIP below.
  environment.etc."fail2ban/filter.d/caddy-status.conf".text = ''
    [Definition]
    datepattern = "ts":{EPOCH}
    failregex = ^.*"remote_ip":"<HOST>".*"status":(401|403|404).*$
    ignoreregex =
  '';
  # Caddy's refusals (403) for sites that are internal or only served through
  # Cloudflare. Only scanners that found the server's own address see those.
  environment.etc."fail2ban/filter.d/caddy-direct.conf".text = ''
    [Definition]
    datepattern = "ts":{EPOCH}
    failregex = ^.*"remote_ip":"<HOST>".*"host":"(?:${
      lib.concatMapStringsSep "|" lib.escapeRegex notDirect
    }|[a-z0-9.-]+\.mur\.mattysgervais\.com)".*"status":403.*$
    ignoreregex =
  '';

  services.fail2ban.jails = {
    DEFAULT.settings = {
      ignorecommand = "${isHome} <ip>";
      ignorecache = "key=\"<ip>\", max-count=1000, max-time=10m";
    };
    caddy-status = {
      settings = {
        enabled = true;
        filter = "caddy-status";
        logpath = "/var/log/caddy/access.log";
        backend = "auto"; # a file, not the journal (the default here is systemd)
        maxretry = 10;
        findtime = "10m";
        bantime = "1h";
        action = "iptables-multiport[name=caddy, port=\"http,https\"]";
      };
    };
    caddy-direct = {
      settings = {
        enabled = true;
        filter = "caddy-direct";
        logpath = "/var/log/caddy/access.log";
        backend = "auto";
        maxretry = 3;
        findtime = "1h";
        bantime = "1h";
        action = "iptables-multiport[name=caddy-direct, port=\"http,https\"]";
      };
    };
  };
  services.fail2ban.ignoreIP = [
    "127.0.0.0/8"
    lanSubnet
    wgSubnet
  ]
  # Never ban Cloudflare edges: that would cut off everyone using that edge.
  ++ cloudflareRanges;

  # The NixOS module only restarts fail2ban when jails change, not filters or actions.
  systemd.services.fail2ban.restartTriggers = lib.mapAttrsToList (_: f: f.source) (
    lib.filterAttrs (n: _: lib.hasPrefix "fail2ban/" n) config.environment.etc
  );
}
