{ lib, ... }:
# `shuttle.backup`: what each service needs from the off-site backup. Services
# fill this in next to their own config; backup/default.nix turns the merged
# result into the restic job and the restore script.
let
  inherit (lib) mkOption types;
in
{
  options.shuttle.backup = {
    paths = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Directories/files included in the restic snapshot.";
    };
    exclude = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Restic exclude patterns (regenerable data, live DB files that are dumped instead).";
    };
    sqlite = mkOption {
      type = types.attrsOf types.str;
      default = { };
      example = {
        "zigbee.db" = "/var/lib/docker/volumes/home-assistant/_data/zigbee.db";
      };
      description = ''
        Live SQLite databases, dump name => file. Snapshotted with `.backup`
        into the dumps dir before each run and installed back on restore.
        Exclude the live file itself via `exclude`.
      '';
    };
    units = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Units (without .service) stopped during a restore and started after.";
    };
    owners = mkOption {
      type = types.attrsOf types.str;
      default = { };
      example = {
        "/var/lib/sonarr" = "sonarr";
      };
      description = "Path => user; the tree is re-owned by name after a restore.";
    };
  };
}
