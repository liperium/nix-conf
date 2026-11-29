{ lib, ... }:
let
  # Pinned by digest in ../../images.json; `nix run .#update` bumps them.
  images = import ../../images.nix { inherit lib; };
in
{
  imports = [ ../../../../modules/programs/invoice-ninja ];

  services.invoice-ninja = {
    enable = true;
    dataDir = "/zfs-data/apps/ml-invoice-ninja";
    secretsFile = ../../../../modules/secrets/invoice-ninja.env;
    imageRef = images.invoice-ninja;
    mysqlImage = images.mysql;
    redisImage = images.redis;
  };
}
