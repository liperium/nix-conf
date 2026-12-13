{ config, lib, ... }:
# Units that keep their data on the zfs-data pool declare it here (from their own
# service folder) with `shuttle.zfsData.units = [ "<unit>" ];`.
#
# Without this they start against the bare /zfs-data directory on the root disk
# whenever the pool fails to import (Dec 2026: the USB JBOD didn't come back
# after a power cut; Immich crashed on missing .immich markers, others wrote
# into / and that data got shadowed once the pool mounted). With it they fail
# to start and show up red in Uptime Kuma instead.
let
  inherit (lib) mkOption types;
  pools = config.boot.zfs.extraPools;
  deps = map (pool: "zfs-import-${pool}.service") pools ++ [ "zfs-mount.service" ];
in
{
  options.shuttle.zfsData.units = mkOption {
    type = types.listOf types.str;
    default = [ ];
    description = "systemd services (without .service) that need the zfs-data pool imported and mounted.";
  };

  # Off in the DR VM, which has no pool (dr-vm.nix forces extraPools = [ ]).
  config.systemd.services = lib.mkIf (pools != [ ]) (
    lib.genAttrs config.shuttle.zfsData.units (_: {
      requires = deps;
      after = deps;
    })
  );
}
