{ pkgs, config, ... }:
{
  services.qbittorrent = {
    enable = true;
    user = "liperium";
    webuiPort = 8182;
    serverConfig = {
      Preferences = {
        WebUI = {
          Username = "admin";
          Password_PBKDF2 = "@ByteArray(gWgVRHk5xzEYpIdDVfuMJA==:j9e/dO7oA787eCwVvamJjouCeGVZUYC7DpCzaqFlTYT05TnzOzRVnHgbGiO/IxtgFIJaIl2BuWSl/TS3M72diQ==)";
        };
      };
    };
  };
  # Runs inside the qvpn namespace (../vpn-namespace).
  systemd.services.qbittorrent = {
    vpnConfinement = {
      enable = true;
      vpnNamespace = "qvpn";
    };
    after = [ "qvpn.service" ];
    requires = [ "qvpn.service" ];
  };

  # qBittorrent runs in the qvpn netns; portMappings only DNATs traffic hitting
  # the qvpn-br bridge, not loopback, so 127.0.0.1:8182 gets connection refused.
  shuttle.sites.qbittorrent = {
    host = "qbittorrent.mur.mattysgervais.com";
    exposure = "internal";
    upstream = "192.168.15.1:8182";
    homer = {
      enable = true;
      name = "qBittorrent";
      group = "Arr*";
      order = 50;
      subtitle = "Torrents";
      icon = "qbittorrent";
      tag = "download";
    };
    monitor.enable = false;
  };
}
