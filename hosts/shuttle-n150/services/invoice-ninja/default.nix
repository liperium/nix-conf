{ lib, ... }:
let
  # Pinned by digest in ../../images.json; `nix run .#update` bumps them.
  images = import ../../images.nix { inherit lib; };
in
{
  shuttle.zfsData.units = [
    "docker-invoice-ninja-app"
    "docker-invoice-ninja-mysql"
    "docker-invoice-ninja-redis"
  ];

  # Off-site backup (see ../backup, which dumps MySQL; data dir is under /zfs-data/apps).
  shuttle.backup = {
    exclude = [
      "/zfs-data/apps/ml-invoice-ninja/mysql" # dumped with mysqldump
      "/zfs-data/apps/ml-invoice-ninja/redis"
    ];
    units = [ "docker-invoice-ninja-app" ];
  };

  imports = [ ../../../../modules/programs/invoice-ninja ];

  services.invoice-ninja = {
    enable = true;
    dataDir = "/zfs-data/apps/ml-invoice-ninja";
    secretsFile = ../../../../modules/secrets/invoice-ninja.env;
    imageRef = images.invoice-ninja;
    mysqlImage = images.mysql;
    redisImage = images.redis;
  };

  shuttle.sites.invoice-ninja = {
    host = "ml-ninja.gsol.ca";
    exposure = "public";
    extraConfig = ''
      root * /zfs-data/apps/ml-invoice-ninja/public
      encode gzip
      php_fastcgi 127.0.0.1:9000 {
        # SCRIPT_FILENAME is the path inside the app container, not on the host.
        root /var/www/html/public
      }
      file_server
    '';
    monitor = {
      name = "ML-Ninja";
      acceptedStatusCodes = [ "200-299" ];
      expiryNotification = false;
    };
  };
}
