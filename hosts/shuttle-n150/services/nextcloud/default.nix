{
  pkgs,
  lib,
  config,
  ...
}:
{
  imports = [ ./keycloak.nix ];

  # Off-site backup (see ../backup; its top-level *.db SQLite files are dumped there).
  shuttle.backup = {
    paths = [
      "/var/lib/nextcloud"
      "/zfs-data/nextcloud/data/liperium/files/Backups"
    ];
    units = [
      "phpfpm-nextcloud"
      "nextcloud-cron"
    ];
    owners = {
      "/var/lib/nextcloud" = "nextcloud";
      "/zfs-data/nextcloud" = "nextcloud";
    };
  };

  shuttle.zfsData.units = [
    "phpfpm-nextcloud"
    "nextcloud-setup"
    "nextcloud-cron"
  ];

  # Nextcloud config

  # OCC commands : sudo -i nextcloud-occ YOUR_OCC_COMMAND
  services.nginx.virtualHosts."localhost".listen = [
    {
      addr = "127.0.0.1";
      port = 8001;
    }
  ];
  services.nextcloud = {
    enable = true;
    configureRedis = true;
    package = pkgs.nextcloud35;
    extraApps = {
      inherit (pkgs.nextcloud35Packages.apps)
        mail
        calendar
        tasks
        contacts
        ;
    };
    hostName = "localhost";
    datadir = "/zfs-data/nextcloud"; # Make sure /zfs-data is mounted as root (systemd stuff), and that ./nextcloud folder is owned by nextcloud
    # No adminpassFile: removed in 26.11, it only seeded the admin at first install.
    # A new admin is created with `nextcloud-occ user:add`.
    config.dbtype = "sqlite";
    settings = {
      trusted_domains = [
        "nextcloud.mattysgervais.com"
        "192.168.1.10" # Trust itself/calls from the proxy
      ];
      trusted_proxies = [
        "192.168.1.10"
        "127.0.0.1"
      ]; # Needed to accept from proxy
      overwriteprotocol = "https"; # Needed to understand comm between proxy
      maxChunkSize = 100000000;
    };
    phpOptions = {
      # https://docs.nextcloud.com/server/latest/admin_manual/configuration_files/big_file_upload_configuration.html
      "post_max_size" = lib.mkForce "16G";
      "upload_max_filesize" = lib.mkForce "16G";
      "max_input_time" = "3600";
      "max_execution_time" = "3600";
    };
    caching.redis = true;
    settings.enabledPreviewProviders = [
      "OC\\Preview\\BMP"
      "OC\\Preview\\GIF"
      "OC\\Preview\\JPEG"
      # "OC\\Preview\\Krita"
      "OC\\Preview\\MarkDown"
      "OC\\Preview\\MP3"
      "OC\\Preview\\OpenDocument"
      "OC\\Preview\\PNG"
      "OC\\Preview\\TXT"
      "OC\\Preview\\XBitmap"
      "OC\\Preview\\HEIC"
    ];
  };
  shuttle.sites.nextcloud = {
    host = "nextcloud.mattysgervais.com";
    exposure = "public";
    upstream = "127.0.0.1:8001";
    # DNS-only in Cloudflare (not proxied): the proxy's upload limits would break
    # sync, so clients connect directly. Hence no Cloudflare-only check, and the
    # cert comes from the HTTP challenge.
    cloudflareOnly = false;
    dnsChallenge = false;
    homer = {
      enable = true;
      group = "Cloud & Tools";
      order = 30;
      subtitle = "Cloud storage";
      type = "Nextcloud";
      proxy.paths = [ "/status.php" ]; # public, no credentials
      icon = "nextcloud";
    };
    monitor.name = "Nextcloud";
  };
}
