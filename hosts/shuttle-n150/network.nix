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
        default = [ "192.168.0.0/16" "10.100.0.0/24" "10.0.0.0/24" ];
        description = "Source ranges allowed to reach internal (*.mur) sites.";
      };
    };

    ntfyTopic = mkOption {
      type = types.str;
      default = "FkFtiV69AO4i21vg";
      description = "ntfy.sh topic for alerts (ZFS ZED, Uptime Kuma).";
    };
  };
}
