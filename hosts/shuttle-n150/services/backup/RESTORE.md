# Restoring the shuttle from the off-site backup

What's in the backup: app configs (`/var/lib/...`, the Home Assistant docker
volume, `/zfs-data/apps`), Immich (photos + DB, without thumbnails/transcodes),
the Nextcloud `liperium/files/backup` folder, and consistent database dumps
(SQLite, PostgreSQL, MySQL). Media, downloads and the Nix store are **not**
backed up: they are re-downloaded or rebuilt. Repository: restic on Backblaze B2,
see `default.nix` in this folder.

You need: the sops age key (`~/.config/sops/age/keys.txt`, on every personal
machine) and this repository. Everything else (B2 keys, repo password) is in
`modules/secrets/restic.yaml`.

## 1. Rebuild the machine

1. Install NixOS on the new disk (any minimal installer).
2. Recreate the data pool, or just a directory if there's no second disk yet:
   `zpool create zfs-data <disks>` (keep the name, `/zfs-data` is hard-coded).
   If the new pool has a different layout, update `hardware-configuration.nix`.
3. Copy the age key to `/home/liperium/.config/sops/age/keys.txt`.
4. Clone nix-conf and build: `sudo nixos-rebuild switch --flake .#shuttle-n150`.
   Services come up empty; that's expected.

## 2. Restore

```sh
sudo restic-offsite snapshots          # pick a snapshot, usually the latest
sudo restic-restore-offsite            # or: --snapshot <id>
```

The script stops the apps, restores every path to its original location, puts
the SQLite databases back, re-imports PostgreSQL (Immich) and MySQL (Invoice
Ninja), re-owns data directories by user name (ids can change on a reinstall),
and starts the apps again. It ends with `systemctl --failed`.

Partial restore of one folder, without touching the rest:

```sh
sudo restic-offsite restore latest --target /tmp/restore --include /var/lib/unifi
```

## 3. Check

- [ ] `systemctl --failed` is empty (or only services that need hardware).
- [ ] Home Assistant: entities, automations, the Zigbee network (bulbs answer).
      The Zigbee stick must be at the same `/dev/serial/by-id/...` path.
- [ ] Immich: log in, recent photos visible, the timeline loads.
- [ ] Nextcloud: log in, `backup` folder present (`nextcloud-occ files:scan liperium` if files are missing).
- [ ] Invoice Ninja: log in, clients and invoices present.
- [ ] Authelia login works for the proxied apps.
- [ ] UniFi controller sees the APs (may need a re-adopt if the IP changed).
- [ ] AdGuard, Uptime Kuma: settings and monitors present.

## 4. Manual follow-ups

- Hydro-Québec integration: re-authenticate (Settings → Devices & services).
- Re-enable the backup timer check: `systemctl list-timers restic-backups-offsite`.
- Media libraries (Jellyfin, \*arr) keep their config; re-scan once media is back.

## Testing this procedure

A safe test VM built from this exact config lives in `hosts/shuttle-n150/dr-vm.nix`
(no LAN, no mail, no off-site backup job, Home Assistant offline). See the header
of that file for the build/boot commands; in the VM run
`restic-restore-offsite --immich-sample 300 --yes`, then `dr-isolate` before
checking services.
