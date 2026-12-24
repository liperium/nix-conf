{ lib, ... }:
# One copy of container output in the journal instead of two.
#
# oci-containers passes `--log-driver=journald` to every container, overriding
# the daemon's `local` (modules/docker.nix). The unit's stdout already goes to
# the journal, so each line was stored twice. `docker logs` keeps working.
{
  options.virtualisation.oci-containers.containers = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule { config.log-driver = lib.mkDefault "local"; });
  };
}
