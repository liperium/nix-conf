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

    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 4"
      "--keep-monthly 6"
    ];
    checkOpts = [ "--with-cache" ]; # metadata check after every run

    timerConfig = {
      OnCalendar = "03:30";
      RandomizedDelaySec = "30m";
      Persistent = true; # catch up if the shuttle was off at 03:30
    };
  };

  # `restic-offsite <cmd>` wrapper with the repo + credentials preloaded.
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "restic-offsite" ''
      set -a
      . ${config.sops.secrets."restic/env".path}
      set +a
      exec ${pkgs.restic}/bin/restic \
        --repository-file ${config.sops.secrets."restic/repository".path} \
        --password-file ${config.sops.secrets."restic/password".path} "$@"
    '')
  ];
}
