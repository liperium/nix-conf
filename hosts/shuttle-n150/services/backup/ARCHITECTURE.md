# Shuttle backup architecture: improvements

Context (2026-11-28): the shuttle (shuttle-n150) now has nightly off-site backups with
restic to Backblaze B2 (`hosts/shuttle-n150/services/backup/` in nix-conf), a restore
script (`restic-restore-offsite`), a runbook (`RESTORE.md`) and a disaster-recovery
test VM (`hosts/shuttle-n150/dr-vm.nix`). Setting it up showed that most of the
complexity comes from how data is laid out, not from the backup tool. These are the
changes that would make backups clearer and easier to maintain.

## 1. Each service declares its own backup needs (biggest win) - DONE 2026-11-29

Implemented as `shuttle.backup` (`options.nix`: `paths`, `exclude`, `sqlite` as
name => file, `units`, `owners` as path => user). Services fill it in at the top of
their module; `default.nix` generates the restic job and restore script from it.
Catch-all dirs (`/var/lib/private`, `/zfs-data/apps`), dump hooks (PostgreSQL, MySQL,
Nextcloud SQLite glob, game worlds) and the restic/B2 wiring stay in `backup/`.
Not done: the "state dir with no declaration" assertion. The original proposal follows.

**Today:** what gets backed up is one hand-maintained list in `backup/default.nix`
(~18 paths, ~25 excludes, the SQLite list, DB dumps, the stop/start list, the
ownership map), disconnected from the services. A service added later is silently
not backed up unless that file is edited.

**Better:** a small `shuttle.backup` option that each service module fills in, in
line with the repo's "self-describing modules" rule:

```nix
# services/uptime-kuma/default.nix
shuttle.backup = {
  paths    = [ "/var/lib/private/uptime-kuma" ];
  sqlite   = [ "/var/lib/private/uptime-kuma/kuma.db" ];
  units    = [ "uptime-kuma" ];
  owner."/var/lib/private/uptime-kuma" = "uptime-kuma";
};
```

The backup module and the restore script are generated from these declarations;
removing a service removes its backup entries. Optional: a build assertion that fails
when a service with a state directory declares nothing (an explicit `paths = [ ]`
opts out on purpose).

## 2. Directory layout by "precious vs. rebuildable"

**Today:** app state is spread across `/var/lib` on a single ext4 SSD (no redundancy,
no snapshots), a docker-internal path (`/var/lib/docker/volumes/home-assistant/_data`),
and one big ZFS dataset holding everything.

**Better:** separate ZFS datasets with a clear rule per dataset.

| Dataset | Contains | Off-site | Local snapshots |
|---|---|---|---|
| `zfs-data/state` | all app configs + databases (one subfolder per service) | yes | hourly/daily |
| `zfs-data/photos` | Immich | yes | daily |
| `zfs-data/nextcloud` | Nextcloud (only `liperium/files/backup` off-site) | partial | daily |
| `zfs-data/media`, `zfs-data/downloads` | Jellyfin media, torrents | no (rebuildable) | no |

Benefits:

- **Back up from a ZFS snapshot:** restic reads a frozen, consistent copy of every
  file, so the SQLite copy step and most excludes go away. Keep the PostgreSQL and
  MySQL dumps as extra insurance.
- **Local undo:** a bad Home Assistant update or a deleted Nextcloud file is a quick
  rollback from a local snapshot (sanoid), no B2 download.
- **App state off the single SSD:** if the SSD dies, reinstall NixOS and the state is
  still on ZFS; the off-site restore becomes the last resort.
- **Home Assistant on a normal path:** a bind mount at `/zfs-data/state/home-assistant`
  instead of a docker volume, easy to find and safe from `docker volume prune`.

Open question: is `zfs-data` a mirror/RAIDZ or a single disk? That decides how much
local snapshots protect.

## 3. Pin container image versions (done 2026-11-29, see images.json)

UniFi, Invoice Ninja and Redis use `:latest`, MySQL uses `:8`. A restore on a new
machine pulls whatever is newest that day, which may not read the restored data
(UniFi + MongoDB especially). Pin them like Home Assistant
(`home-assistant:2026.11.3`) so a restore runs the versions the backup came from.

## 4. Smaller things

- **Fixed uids/gids for service users:** restored files already have the right
  owners; the restore script's re-ownership step becomes unnecessary.
- **Scheduled restore test:** run the DR VM monthly, unattended (restore latest,
  check services, report to Home Assistant), so a broken backup shows up before it's
  needed.
- **Inventory:** generate a `BACKUP-INVENTORY.md` from the per-service declarations
  so it's always clear what is covered.

## Suggested order

1. Finish the first restore test in the DR VM (baseline that works).
2. Items 1 and 3: config-only, no data moves, low risk.
3. Item 2, one service at a time, with the verified backup as the safety net. Home
   Assistant first (small, easy to check).
