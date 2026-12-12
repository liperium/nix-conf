{ lib, ... }:
# Values shared across the shuttle's modules (firewall, Caddy, AdGuard, Kuma,
# ZED). Read them as `config.shuttle.network.*` / `config.shuttle.ntfyTopic`.
let
  inherit (lib) mkOption types;
in
{
  options.shuttle = {
    network = {
      serverIp = mkOption {
        type = types.str;
        default = "192.168.1.10";
        description = "The shuttle's LAN address (what *.mattysgervais.com resolves to on the LAN).";
      };
      lanSubnet = mkOption {
        type = types.str;
        default = "192.168.1.0/24";
      };
      wgSubnet = mkOption {
        type = types.str;
        default = "10.100.0.0/24";
      };
      internalRanges = mkOption {
        type = types.listOf types.str;
        # Wider than lanSubnet: also covers the qvpn bridge (192.168.15.0/24)
        # and the 10.0.0.0/24 network on enp1s0.
        default = [
          "192.168.0.0/16"
          "10.100.0.0/24"
          "10.0.0.0/24"
        ];
        description = "Source ranges allowed to reach internal (*.mur) sites.";
      };
      cloudflareRanges = mkOption {
        type = types.listOf types.str;
        # https://www.cloudflare.com/ips-v4
        default = [
          "173.245.48.0/20"
          "103.21.244.0/22"
          "103.22.200.0/22"
          "103.31.4.0/22"
          "141.101.64.0/18"
          "108.162.192.0/18"
          "190.93.240.0/20"
          "188.114.96.0/20"
          "197.234.240.0/22"
          "198.41.128.0/17"
          "162.158.0.0/15"
          "104.16.0.0/13"
          "104.24.0.0/14"
          "172.64.0.0/13"
          "131.0.72.0/22"
        ];
        description = "Cloudflare proxy (edge) IPv4 ranges.";
      };
    };

    ntfyTopic = mkOption {
      type = types.str;
      default = "FkFtiV69AO4i21vg";
      description = "ntfy.sh topic for alerts (ZFS ZED, Uptime Kuma).";
    };
  };
}
