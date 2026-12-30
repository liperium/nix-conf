# Gives the machine an empty `/` at every boot, on btrfs, keeping the previous ones.
#
# Before mounting /, exchange @root with an empty subvolume at @old_roots/<date>.
# If creation or exchange fails, the existing @root stays in place.
{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  cfg = config.resetRoot;
in
{
  options.resetRoot = {
    enable = lib.mkEnableOption "an empty btrfs / at every boot";
    device = lib.mkOption {
      type = lib.types.path;
      description = "The btrfs filesystem that holds @root and @old_roots.";
    };
    keepDays = lib.mkOption {
      type = lib.types.ints.positive;
      default = 30;
      description = "Delete old roots after this many days.";
    };
    keepAtLeast = lib.mkOption {
      type = lib.types.ints.positive;
      default = 3;
      description = "Always keep this many of the newest old roots (e.g. if the clock is wrong).";
    };
  };

  config = lib.mkIf cfg.enable {
    fileSystems."/" = {
      device = lib.mkForce cfg.device;
      fsType = lib.mkForce "btrfs";
      # mkForce drops the options meant for the old root subvolume, but also x-initrd.mount, which
      # NixOS adds itself. Without it `/` is not mounted and the system runs from the initramfs.
      options = lib.mkForce [
        "x-initrd.mount"
        "subvol=@root"
        "compress=zstd:1"
      ];
    };

    # To get a forgotten file back. Root only: it holds old copies of /etc/shadow.
    fileSystems."/old-roots" = {
      device = cfg.device;
      fsType = "btrfs";
      options = [
        "subvol=@old_roots"
        "ro"
        "nofail"
      ];
    };

    boot.initrd.systemd.services.reset-root = {
      description = "Replace / with an empty subvolume";
      wantedBy = [ "initrd.target" ];
      requires = [ "${utils.escapeSystemdPath cfg.device}.device" ];
      after = [ "${utils.escapeSystemdPath cfg.device}.device" ];
      before = [ "sysroot.mount" ];
      unitConfig.DefaultDependencies = false;
      serviceConfig.Type = "oneshot";
      # Only coreutils, mount and btrfs exist here.
      script = ''
        set -euo pipefail
        shopt -s nullglob
        top=/run/reset-root
        mkdir -p "$top"
        mount -t btrfs -o subvolid=5 ${lib.escapeShellArg cfg.device} "$top"
        trap 'umount "$top"' EXIT

        if [[ ! -e "$top/@old_roots" ]]; then
          btrfs subvolume create "$top/@old_roots"
          chmod 700 "$top/@old_roots"
        fi

        if [[ -e "$top/@root" ]]; then
          name=$(date +%Y-%m-%d_%H-%M-%S)
          # mv into an existing directory would nest the root inside it.
          while [[ -e "$top/@old_roots/$name" ]]; do
            sleep 1
            name=$(date +%Y-%m-%d_%H-%M-%S)
          done
          replacement="$top/@old_roots/$name"
          btrfs subvolume create "$replacement"
          mv --exchange --no-copy -T "$replacement" "$top/@root"
        else
          btrfs subvolume create "$top/@root"
        fi

        # Oldest first, by name. Anything not named like a date is left alone.
        d='[0-9][0-9]'
        old=("$top/@old_roots/"$d$d-$d-''${d}_$d-$d-$d)
        limit=$(date -d '-${toString cfg.keepDays} days' +%Y-%m-%d_%H-%M-%S)
        for ((i = 0; i < ''${#old[@]} - ${toString cfg.keepAtLeast}; i++)); do
          if [[ "''${old[i]##*/}" < "$limit" ]]; then
            btrfs subvolume delete --recursive "''${old[i]}" || true
          fi
        done
      '';
    };
  };
}
