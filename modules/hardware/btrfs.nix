{
  config,
  pkgs,
  lib,
  ...
}:

{
  # Applies to newly written files only. zstd:1 is the cheapest level; btrfs skips files
  # that do not compress well (most game assets, media).
  fileSystems."/".options = [ "compress=zstd:1" ];

  # Btrfs special configs for apps
  virtualisation.docker = {
    storageDriver = "btrfs";
  };
}
