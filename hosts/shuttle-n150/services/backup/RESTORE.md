# Restoring the shuttle from the off-site backup

What's in the backup: app configs (`/var/lib/...`, the Home Assistant docker
volume, `/zfs-data/apps`), Immich (photos + DB, without thumbnails/transcodes),
the Nextcloud `liperium/files/backup` folder, and consistent database dumps
(SQLite, PostgreSQL, MySQL). Media, downloads and the Nix store are **not**
backed up: they are re-downloaded or rebuilt. Repository: restic on Backblaze B2,
see `default.nix` in this folder. Each service declares its own paths in
`shuttle.backup` (in `services/<name>/default.nix`; options in `options.nix`).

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
the SQLite databases back, re-imports PostgreSQL (Immich, Keycloak) and MySQL (Invoice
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
- [ ] Keycloak: `systemctl is-active keycloak`, then `curl -s localhost:8085/realms/<realm>` answers; the admin
      console lists the users and clients, and a user can log in (with 2FA).
- [ ] UniFi controller sees the APs (may need a re-adopt if the IP changed).
- [ ] AdGuard, Uptime Kuma: up. Both are declared in nix-conf and not backed up. Kuma starts
      empty: create the admin account in its web UI, then `systemctl restart uptime-kuma`
      so the declared monitors are written in.

## 4. Manual follow-ups

- **UniFi:** its live MongoDB is not backed up; the controller starts empty. In the
  setup wizard choose "restore from backup" and upload the newest
  `/var/lib/unifi/data/backup/autobackup/*.unf`. Keep UniFi's auto-backup set to
  **daily** (Settings → System → Backups), otherwise you lose up to a month.
- **Immich:** thumbnails and transcoded videos are not backed up. After the restore,
  run Administration → Jobs → *Generate Thumbnails* and *Transcode Videos* ("Missing").
- **Home Assistant:** custom integrations reinstall their Python packages on first
  start (`/config/deps` is not backed up), so it needs internet the first time.
  Re-authenticate Hydro-Québec (Settings → Devices & services).
- Check the backup timer is back: `systemctl list-timers 'restic-*'`.
- Media libraries (Jellyfin, \*arr) keep their config; re-scan once media is back.

## Last restore drill

**2026-12-23**, snapshot `83ec346f` (42.8 GiB), in the DR VM, after the move to Keycloak
(Immich photos sampled). Keycloak: 3 users, 3 groups and the 3 clients are back; a user login
and an admin login with 2FA both worked. Immich 15,248 assets, server up; Nextcloud 7 users, up;
Home Assistant container up. Not checked this time: Home Assistant entities, Invoice Ninja data.
Bug found and fixed: the script didn't stop the apps before restoring (systemctl refuses the
whole command when one unit doesn't exist, and most apps have no timer).
Expected noise: `extension "vectors"` errors in the PostgreSQL step (Immich starts fine), and in
the VM fail2ban (no Caddy log) and home-manager show as failed.

### Earlier: 2026-11-28

**2026-11-28**, snapshot `c3ad28c2` (70.8 GiB), in the DR VM: 37.2 GiB restored in
8 min (Immich photos sampled). Verified against the live shuttle: Home Assistant
466 entities / 10 automations / 6 Zigbee devices; Immich DB 15,102 assets, server
up; Invoice Ninja 5 clients / 19 invoices; Nextcloud users + `Backups` folder;
Authelia, Uptime Kuma, AdGuard up with their data. Bugs found and fixed in the
script: PostgreSQL dump permissions, Immich sample listing, restored SQLite
ownership, missing Immich `.immich` markers, false failures for disabled units.

## Testing this procedure

A safe test VM built from this exact config lives in `hosts/shuttle-n150/dr-vm.nix`
(no LAN, no mail, no off-site backup job, Home Assistant offline). See the header
of that file for the build/boot commands; in the VM run
`restic-restore-offsite --immich-sample 300 --yes`, then `dr-isolate` before
checking services.
