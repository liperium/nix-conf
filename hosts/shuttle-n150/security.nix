{ config, ... }:
let
  # Edit in ../network.nix when the LAN changes; every rule below picks it up.
  inherit (config.shuttle.network) lanSubnet wgSubnet cloudflareRanges;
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

  services.fail2ban.jails = {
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
  };
  services.fail2ban.ignoreIP = [
    "127.0.0.0/8"
    lanSubnet
    wgSubnet
  ]
  # Never ban Cloudflare edges: that would cut off everyone using that edge.
  ++ cloudflareRanges;
}
