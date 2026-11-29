{ config, pkgs, lib, ... }:
# Off-site backups of app configs + selected data to Backblaze B2 with restic.
# Encrypted client-side; repo password + B2 keys live in sops (restic.yaml).
#
# Manual commands (as root):
#   restic-offsite snapshots              # list snapshots
#   restic-offsite restore latest --target /tmp/restore --include /var/lib/unifi
#   systemctl start restic-backups-offsite  # run a backup now
#
# Results are reported to Home Assistant through local webhooks: success updates
# sensor.offsite_backup_last_success, failure sends a phone notification.
let
  dumps = "/var/backup/restic-dumps";
  # Copies of game-server worlds (+ small settings files), refreshed before each
  # backup. Kept on disk after a restore; copy a world back into a server by hand.
  gameWorlds = "/var/backup/game-worlds";
  haVolume = "/var/lib/docker/volumes/home-assistant/_data";
  haWebhook = id: "http://127.0.0.1:8123/api/webhook/${id}";
  webhookOk = "953bf628a1e9e35788fce165e4655670";
  webhookFail = "8b89a03b3600a3f03d3f17765716523a";

  sqlite = "${pkgs.sqlite}/bin/sqlite3";
  # Live SQLite files can't be copied safely while in use; snapshot them with
  # `.backup` into the dump dir (name => source).
  sqliteDbs = {
    "home-assistant_v2.db" = "${haVolume}/home-assistant_v2.db";
    "zigbee.db" = "${haVolume}/zigbee.db";
    "authelia.sqlite3" = "/var/lib/authelia-main/db.sqlite3";
    "uptime-kuma.db" = "/var/lib/private/uptime-kuma/kuma.db";
  };

  resticOffsite = pkgs.writeShellScriptBin "restic-offsite" ''
    set -a
    . ${config.sops.secrets."restic/env".path}
    set +a
    exec ${pkgs.restic}/bin/restic \
      --repository-file ${config.sops.secrets."restic/repository".path} \
      --password-file ${config.sops.secrets."restic/password".path} "$@"
  '';

  # Units that read/write restored data: stopped during the restore, started after.
  # (invoice-ninja-mysql stays up: the SQL dump is imported into it.)
  appUnits = [
    "docker-homeassistant" "docker-unifi" "docker-invoice-ninja-app"
    "immich-server" "immich-machine-learning" "phpfpm-nextcloud" "nextcloud-cron"
    "authelia-main" "uptime-kuma" "adguardhome" "jellyfin" "seerr"
    "sonarr" "radarr" "prowlarr" "bazarr" "pufferpanel" "stash" "matter-server"
    "mtg-deck-tool"
  ];

  # Restored files keep their numeric uid/gid; on a reinstalled system the
  # service users may get different ids, so re-own each tree by user name.
  ownership = {
    "/var/lib/authelia-main" = "authelia-main";
    "/var/lib/nextcloud" = "nextcloud";
    "/zfs-data/nextcloud" = "nextcloud";
    "/zfs-data/immich" = "immich";
    "/var/lib/jellyfin" = "jellyfin";
    "/var/lib/sonarr" = "sonarr";
    "/var/lib/radarr" = "radarr";
    "/var/lib/prowlarr" = "prowlarr";
    "/var/lib/bazarr" = "bazarr";
    "/var/lib/stash" = "stash";
    "/var/lib/pufferpanel" = "pufferpanel";
  };

  restoreScript = pkgs.writeShellApplication {
    name = "restic-restore-offsite";
    runtimeInputs = with pkgs; [ coreutils gnugrep gnused findutils systemd docker
      config.services.postgresql.package util-linux ];
    text = ''
      # Restore the latest off-site snapshot onto this machine. See RESTORE.md.
      #   restic-restore-offsite [--snapshot ID] [--immich-sample N] [--yes]
      snapshot=latest; sample=0; yes=0
      while [ $# -gt 0 ]; do
        case "$1" in
          --snapshot) snapshot="$2"; shift 2 ;;
          --immich-sample) sample="$2"; shift 2 ;;
          --yes) yes=1; shift ;;
          *) echo "unknown argument: $1" >&2; exit 2 ;;
        esac
      done
      [ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
      r() { ${resticOffsite}/bin/restic-offsite "$@"; }
      step() { echo; echo "==> $*"; }

      step "Snapshot"
      r snapshots "$snapshot" --compact
      if [ "$yes" != 1 ]; then
        read -rp "Restore this over the live system? Running apps are stopped. [y/N] " a
        [ "$a" = y ] || exit 1
      fi

      step "Stopping apps"
      for u in ${lib.concatStringsSep " " appUnits}; do
        systemctl stop "$u.service" "$u.timer" 2>/dev/null || true
      done

      step "Restoring files ($snapshot)"
      excl=()
      if [ "$sample" -gt 0 ]; then
        excl=(--exclude /zfs-data/immich/library --exclude /zfs-data/immich/upload)
      fi
      r restore "$snapshot" --target / "''${excl[@]}"
      if [ "$sample" -gt 0 ]; then
        step "Restoring a sample of $sample Immich files"
        list=$(mktemp)
        r ls --recursive "$snapshot" /zfs-data/immich/library /zfs-data/immich/upload \
          | grep -iE '\.(jpe?g|heic|png|webp|mp4|mov)$' | head -n "$sample" > "$list" || true
        if [ -s "$list" ]; then r restore "$snapshot" --target / --include-file "$list"; fi
        rm -f "$list"
      fi

      dumps=${dumps}
      step "SQLite databases"
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: dest: ''
        if [ -f "$dumps/${name}" ]; then
          rm -f "${dest}" "${dest}-wal" "${dest}-shm"
          install -D -m 600 "$dumps/${name}" "${dest}"
          # Same owner as its folder (e.g. DynamicUser services can't open root-owned files).
          chown --reference="$(dirname "${dest}")" "${dest}"
          echo "  ${dest}"
        fi
      '') sqliteDbs)}
      for f in "$dumps"/nextcloud-*.db; do
        [ -f "$f" ] || continue
        dest=/zfs-data/nextcloud/data/''${f##*/nextcloud-}
        rm -f "$dest" "$dest-wal" "$dest-shm"
        install -m 640 "$f" "$dest"; echo "  $dest"
      done

      step "PostgreSQL (Immich)"
      if [ -f "$dumps/postgres.sql" ]; then
        grep -oP '^CREATE DATABASE \K[^ ]+' "$dumps/postgres.sql" | grep -vxE 'postgres|template[01]' \
          | while read -r db; do
              runuser -u postgres -- dropdb --force --if-exists "$db"
            done
        # Roles/extensions that already exist produce harmless errors.
        # Read as root (the dump dir is 0700) and feed it to psql on stdin.
        runuser -u postgres -- psql -q -o /dev/null postgres < "$dumps/postgres.sql" 2>&1 \
          | grep -vE 'already exists|collation version|^(DETAIL|HINT):' || true
      fi

      step "MySQL (Invoice Ninja)"
      if [ -f "$dumps/invoice-ninja.sql" ]; then
        systemctl start docker-invoice-ninja-mysql.service
        for _ in $(seq 60); do
          [ "$(docker inspect -f '{{.State.Health.Status}}' invoice-ninja-mysql 2>/dev/null)" = healthy ] && break
          sleep 2
        done
        docker exec -i invoice-ninja-mysql sh -c \
          'mysql -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE"' < "$dumps/invoice-ninja.sql" 2>&1 \
          | grep -v 'Using a password' || true
      fi

      step "Immich folder markers"
      # Immich refuses to start unless every storage folder has a .immich marker;
      # thumbs/encoded-video are not backed up, so recreate any missing ones.
      for d in thumbs encoded-video library upload backups profile; do
        mkdir -p "/zfs-data/immich/$d"
        if [ ! -f "/zfs-data/immich/$d/.immich" ]; then
          echo "restored marker" > "/zfs-data/immich/$d/.immich"; echo "  created $d/.immich"
        fi
      done

      step "Ownership"
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (dir: user: ''
        if [ -d "${dir}" ] && id -u ${user} >/dev/null 2>&1; then
          chown -R ${user}:"$(id -gn ${user})" "${dir}"; echo "  ${dir} -> ${user}"
        fi
      '') ownership)}
      rm -rf "$dumps"

      step "Starting apps"
      for u in ${lib.concatStringsSep " " appUnits}; do
        # Only units that exist and are wanted on this system (skips disabled ones).
        if [ "$(systemctl show -p LoadState --value "$u.service")" = loaded ] \
          && systemctl is-enabled -q "$u.service" 2>/dev/null; then
          systemctl start "$u.service" || echo "  FAILED: $u"
        fi
        if systemctl cat "$u.timer" >/dev/null 2>&1; then systemctl start "$u.timer" || true; fi
      done

      step "Done. Follow the checks in RESTORE.md."
      systemctl --failed --no-pager || true
    '';
  };
in
{
  sops.secrets."restic/repository" = {
    sopsFile = ../../../../modules/secrets/restic.yaml;
    key = "repository";
  };
  sops.secrets."restic/password" = {
    sopsFile = ../../../../modules/secrets/restic.yaml;
    key = "password";
  };
  sops.secrets."restic/env" = {
    sopsFile = ../../../../modules/secrets/restic.yaml;
    key = "env";
  };

  services.restic.backups.offsite = {
    initialize = true;
    repositoryFile = config.sops.secrets."restic/repository".path;
    passwordFile = config.sops.secrets."restic/password".path;
    environmentFile = config.sops.secrets."restic/env".path;

    paths = [
      dumps
      gameWorlds
      # App configs
      haVolume
      "/var/lib/unifi"
      "/var/lib/authelia-main"
      "/var/lib/private" # DynamicUser services: AdGuard Home, Uptime Kuma, ...
      "/var/lib/nextcloud"
      "/var/lib/jellyfin"
      "/var/lib/jellyseerr"
      "/var/lib/sonarr"
      "/var/lib/radarr"
      "/var/lib/prowlarr"
      "/var/lib/bazarr"
      "/var/lib/pufferpanel"
      "/var/lib/stash"
      "/var/lib/matter-server"
      "/zfs-data/apps"
      # Data
      "/zfs-data/immich"
      "/zfs-data/nextcloud/data/liperium/files/Backups"
    ];

    exclude = [
      # Snapshotted into ${dumps} instead
      "${haVolume}/home-assistant_v2.db*"
      "${haVolume}/zigbee.db*"
      "/var/lib/authelia-main/db.sqlite3*"
      "/var/lib/private/uptime-kuma/kuma.db*"
      "/zfs-data/apps/ml-invoice-ninja/mysql" # dumped with mysqldump
      "/zfs-data/apps/ml-invoice-ninja/redis"
      # Regenerable / bulky
      "${haVolume}/backups"
      "${haVolume}/tts"
      "${haVolume}/deps"
      "/var/lib/unifi/data/db" # live MongoDB; UniFi autobackups (data/backup) are kept
      "/var/lib/unifi/log"
      "/var/lib/jellyfin/metadata"
      "/var/lib/jellyfin/transcodes"
      "/var/lib/jellyfin/log"
      "/var/lib/stash/generated"
      "/var/lib/stash/cache"
      "/var/lib/*/MediaCover"
      "/var/lib/*/logs"
      "/zfs-data/immich/thumbs"
      "/zfs-data/immich/encoded-video"
      "/var/lib/private/AdGuardHome/data/querylog.json*" # DNS query history, not settings
      "/var/lib/private/atticd" # Nix binary cache: rebuilt from nix-conf
      # Game servers: only the worlds are kept, copied to ${gameWorlds} before
      # each run; the game installs themselves are re-downloaded.
      "/var/lib/pufferpanel/servers"
      "*.log"
      "*.log.*"
    ];

    backupPrepareCommand = ''
      set -euo pipefail
      rm -rf ${dumps}
      install -d -m 700 ${dumps}

      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: src: ''
        if [ -f "${src}" ]; then ${sqlite} "${src}" ".backup '${dumps}/${name}'"; fi
      '') sqliteDbs)}

      # Nextcloud uses SQLite too; its DB file sits at the top of the data dir.
      for db in /zfs-data/nextcloud/data/*.db; do
        if [ -f "$db" ]; then ${sqlite} "$db" ".backup '${dumps}/nextcloud-$(basename "$db")'"; fi
      done

      # PostgreSQL (Immich)
      ${pkgs.util-linux}/bin/runuser -u postgres -- \
        ${config.services.postgresql.package}/bin/pg_dumpall > ${dumps}/postgres.sql

      # Game worlds: Minecraft (any dir with level.dat) and Valheim (worlds_local*),
      # plus each server's small top-level settings files (server.properties, *.json).
      servers=/var/lib/pufferpanel/servers
      if [ -d "$servers" ]; then
        install -d -m 700 ${gameWorlds}
        for s in "$servers"/*/; do
          id=$(basename "$s"); out=${gameWorlds}/$id
          mkdir -p "$out"
          ${pkgs.findutils}/bin/find "$s" -maxdepth 1 -type f \
            \( -name '*.properties' -o -name '*.json' -o -name '*.txt' \) -size -1024k \
            -exec cp -p -t "$out" {} +
          { ${pkgs.findutils}/bin/find "$s" -maxdepth 3 -name level.dat -printf '%h\n'
            ${pkgs.findutils}/bin/find "$s" -type d -name 'worlds_local*' -path '*/IronGate/Valheim/*'
          } | while read -r w; do
            rel=''${w#"$s"}
            mkdir -p "$out/$rel"
            ${pkgs.rsync}/bin/rsync -a --delete "$w/" "$out/$rel/"
          done
        done
        # Servers that no longer exist
        for o in ${gameWorlds}/*/; do
          [ -d "$servers/$(basename "$o")" ] || rm -rf "$o"
        done
      fi

      # Invoice Ninja MySQL (container)
      ${pkgs.docker}/bin/docker exec invoice-ninja-mysql sh -c \
        'mysqldump --single-transaction --no-tablespaces -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE"' \
        > ${dumps}/invoice-ninja.sql
    '';

    # Runs after success *and* failure; report to Home Assistant either way.
    backupCleanupCommand = ''
      rm -rf ${dumps}
      if [ "''${SERVICE_RESULT:-success}" = success ]; then
        ${pkgs.curl}/bin/curl -fsS -m 10 -X POST ${haWebhook webhookOk} || true
      else
        ${pkgs.curl}/bin/curl -fsS -m 10 -X POST -H 'Content-Type: application/json' \
          -d "{\"result\": \"$SERVICE_RESULT\"}" ${haWebhook webhookFail} || true
      fi
    '';

    # Prune + check run weekly in restic-maintenance-offsite (below), not nightly.
    pruneOpts = [ ];
    checkOpts = [ ];

    timerConfig = {
      OnCalendar = "03:30";
      RandomizedDelaySec = "30m";
      Persistent = true; # catch up if the shuttle was off at 03:30
    };
  };

  # Weekly: apply retention (7 daily, 4 weekly, 6 monthly) and verify the repo.
  systemd.services.restic-maintenance-offsite = {
    description = "Prune and check the off-site restic repository";
    after = [ "network-online.target" "restic-backups-offsite.service" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      CacheDirectory = "restic-backups-offsite"; # share the backup job's cache
      Environment = "RESTIC_CACHE_DIR=/var/cache/restic-backups-offsite";
    };
    script = ''
      ${resticOffsite}/bin/restic-offsite forget --prune \
        --keep-daily 7 --keep-weekly 4 --keep-monthly 6
      ${resticOffsite}/bin/restic-offsite check --with-cache
    '';
    postStop = ''
      if [ "$SERVICE_RESULT" != success ]; then
        ${pkgs.curl}/bin/curl -fsS -m 10 -X POST -H 'Content-Type: application/json' \
          -d "{\"result\": \"maintenance: $SERVICE_RESULT\"}" ${haWebhook webhookFail} || true
      fi
    '';
  };
  systemd.timers.restic-maintenance-offsite = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "Sun 05:00"; # after the nightly backup window
      Persistent = true;
    };
  };

  # `restic-offsite <cmd>` wrapper with the repo + credentials preloaded.
  # `restic-restore-offsite`: disaster-recovery restore, see ./RESTORE.md.
  environment.systemPackages = [ resticOffsite restoreScript ];
}
