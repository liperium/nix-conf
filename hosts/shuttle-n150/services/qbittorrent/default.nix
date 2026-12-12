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
      group = "Downloads";
      order = 50;
      subtitle = "Torrents";
      type = "qBittorrent";
      proxy = {
        paths = [
          "/api/v2/transfer/info"
          "/api/v2/torrents/info"
        ];
        # Options > WebUI > API key (qBittorrent >= 5.2).
        headers.Authorization = "Bearer {env.QBITTORRENT_API_KEY}";
      };
      icon = "qbittorrent";
    };
    monitor.enable = false;
  };
}
