{ config, ... }:
let
  # Edit in ../network.nix when the LAN changes; every rule below picks it up.
  inherit (config.shuttle.network) lanSubnet wgSubnet;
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
  # Define a custom filter for Caddy
  environment.etc."fail2ban/filter.d/caddy-status.conf".text = ''
    [Definition]
    failregex = ^.*"remote_ip":"<HOST>".*"status":(401|403|404).*$
    ignoreregex =
  '';

  services.fail2ban.jails = {
    caddy-status = {
      settings = {
        enabled = true;
        filter = "caddy-status";
        logpath = "/var/log/caddy/access.log";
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
  ];
}
