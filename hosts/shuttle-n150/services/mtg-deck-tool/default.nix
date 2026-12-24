{ config, inputs, ... }:
{
  # Off-site backup: data dir is under /zfs-data/apps (see ../backup).
  shuttle.backup.units = [ "mtg-deck-tool" ];
  shuttle.zfsData.units = [ "mtg-deck-tool" ];

  imports = [ inputs.mtg-deck-tool.nixosModules.default ];

  # Caddy fronts this at mtg-deck.mattysgervais.com (behind Keycloak: the app
  # has no auth of its own). No firewall port needed, it binds loopback.
  services.mtg-deck-tool = {
    enable = true;
    address = "127.0.0.1";
    port = 8090;
    dataDir = "/zfs-data/apps/mtg-deck";
  };

  # No auth of its own, so the Keycloak login is load-bearing.
  shuttle.sites.mtg-deck-tool = {
    host = "mtg-deck.mattysgervais.com";
    exposure = "public";
    ssoGroups = [
      "admins"
      "family"
      "friends"
    ];
    upstream = "127.0.0.1:${toString config.services.mtg-deck-tool.port}";
    monitor.name = "MTG Deck";
  };
}
