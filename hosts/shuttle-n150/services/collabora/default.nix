{
  config,
  lib,
  pkgs,
  ...
}:
# Nextcloud Office: Collabora Online (coolwsd) + Nextcloud's richdocuments app.
#
# Browsers load the editor from office.mattysgervais.com (via Cloudflare).
# Server-to-server traffic stays on the box:
#   Nextcloud -> Collabora   discovery over http://127.0.0.1:9980 (wopi_url)
#   Collabora -> Nextcloud   WOPI callbacks to nextcloud.mattysgervais.com, which
#                            /etc/hosts pins to the LAN IP (the box resolves via
#                            1.1.1.1, which would hairpin through the router)
let
  port = 9980;
  host = "office.mattysgervais.com";
  nc = config.services.nextcloud;
  ncHost = "nextcloud.mattysgervais.com";
  # Match the app to the server's major version (bumps with services.nextcloud.package).
  ncApps = pkgs."nextcloud${lib.versions.major nc.package.version}Packages".apps;
in
{
  services.collabora-online = {
    enable = true;
    inherit port;
    settings = {
      # Caddy terminates TLS; coolwsd speaks plain HTTP on loopback only.
      ssl = {
        enable = false;
        termination = true;
      };
      # loopback alone binds only [::1]; Caddy and Nextcloud use 127.0.0.1.
      net = {
        listen = "loopback";
        proto = "IPv4";
      };
      storage.wopi."@allow" = true;
      # Discovery advertises this host to browsers; without it, it echoes the
      # request Host (127.0.0.1:9980) and activate-config stores that as public URL.
      server_name = host;
    };
    # Only our Nextcloud may open documents here.
    aliasGroups = [ { host = "https://${ncHost}:443"; } ];
  };

  networking.hosts.${config.shuttle.network.serverIp} = [
    ncHost
    host
  ];

  services.nextcloud.extraApps.richdocuments = ncApps.richdocuments;

  # richdocuments keeps its settings in the DB, not config.php: set them with occ.
  systemd.services.nextcloud-richdocuments-config = {
    description = "Point Nextcloud Office at the local Collabora";
    wantedBy = [ "multi-user.target" ];
    requires = [ "nextcloud-setup.service" ];
    after = [
      "nextcloud-setup.service"
      "coolwsd.service"
    ];
    wants = [ "coolwsd.service" ];
    path = [ nc.occ ];
    serviceConfig = {
      Type = "oneshot";
      User = "nextcloud";
    };
    script = ''
      nextcloud-occ config:app:set richdocuments wopi_url --value="http://127.0.0.1:${toString port}"
      # Collabora's WOPI calls reach Nextcloud via Caddy on the LAN IP.
      nextcloud-occ config:app:set richdocuments wopi_allowlist --value="127.0.0.1,::1,${config.shuttle.network.serverIp}"
      # Fetches discovery; coolwsd can take a few seconds to come up, so retry.
      for _ in $(seq 1 12); do
        if nextcloud-occ richdocuments:activate-config; then
          # activate-config rewrites the public URL from discovery; pin it back.
          nextcloud-occ config:app:set richdocuments public_wopi_url --value="https://${host}"
          exit 0
        fi
        sleep 5
      done
      exit 1
    '';
  };
  shuttle.zfsData.units = [ "nextcloud-richdocuments-config" ]; # Nextcloud's config lives on the pool

  shuttle.sites.collabora = {
    inherit host;
    exposure = "public";
    upstream = "127.0.0.1:${toString port}";
    monitor.name = "Collabora";
  };
}
