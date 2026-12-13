{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.stash;
  community = import ./plugins.nix { inherit lib pkgs; };
  libraryPath = "/zfs-data/apps/stash/videos";
  # sops (modules/secrets/stashdb); read by the root pre-start step below.
  stashdbKeyFile = config.sops.secrets.stashdb.path;
  stashdbEndpoint = "https://stashdb.org/graphql";

  # mutableSettings only seeds config.yml when it is missing, so the keys Nix owns
  # are forced into the live file on every start; everything else stays UI-owned.
  # Runs as root ("+") to read the key file, then hands ownership back to stash.
  syncCommunity = pkgs.writeShellScript "stash-sync-community" ''
    set -euo pipefail
    PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.rsync
        pkgs.yq-go
      ]
    }
    conf=${cfg.dataDir}/config.yml

    # Copy (no --delete) so files the scripts write beside themselves survive:
    # config.ini, cache.json, logs, plus anything installed from the UI.
    for kind in plugins scrapers; do
      case $kind in
        plugins) src=${community.plugins} ;;
        scrapers) src=${community.scrapers} ;;
      esac
      install -d -m 0750 -o ${cfg.user} -g ${cfg.group} ${cfg.dataDir}/$kind
      rsync -rL --chmod=Du=rwx,Dg=rx,Do=,Fu=rw,Fg=r,Fo= "$src/" ${cfg.dataDir}/$kind/
      chown -R ${cfg.user}:${cfg.group} ${cfg.dataDir}/$kind
    done

    yq -i '
      .plugins_path = "${cfg.dataDir}/plugins" |
      .scrapers_path = "${cfg.dataDir}/scrapers"
    ' "$conf"

    if [[ -s ${stashdbKeyFile} ]]; then
      key=$(< ${stashdbKeyFile}) yq -i '
        .stash_boxes = ((.stash_boxes // []) | map(select(.endpoint != "${stashdbEndpoint}")))
          + [{"name": "StashDB", "endpoint": "${stashdbEndpoint}", "apikey": strenv(key)}]
      ' "$conf"
    else
      echo "stash: ${stashdbKeyFile} missing, StashDB not configured" >&2
    fi

    # Holds the JWT/session keys and password hash.
    chown ${cfg.user}:${cfg.group} "$conf"
    chmod 0600 "$conf"
  '';
in
{
  shuttle.zfsData.units = [ "stash" ];

  # Off-site backup (see ../backup).
  shuttle.backup = {
    paths = [ "/var/lib/stash" ];
    exclude = [
      "/var/lib/stash/generated"
      "/var/lib/stash/cache"
    ];
    units = [ "stash" ];
    owners."/var/lib/stash" = "stash";
  };

  sops.secrets.stashdb = {
    sopsFile = ../../../../modules/secrets/stashdb;
    format = "binary";
    restartUnits = [ "stash.service" ];
  };

  services.stash = {
    enable = true;
    username = "liperium";
    passwordFile = "/zfs-data/apps/stash/secrets/password";
    jwtSecretKeyFile = "/zfs-data/apps/stash/secrets/jwt-secret";
    sessionStoreKeyFile = "/zfs-data/apps/stash/secrets/session-key";
    settings.stash = [
      {
        path = libraryPath;
        excludeimage = true;
      }
    ];
  };

  systemd.services.stash = {
    # Scrapers and plugins exec `python`; ahead of the bare python3 the module adds.
    path = lib.mkBefore [ community.python ];
    serviceConfig = {
      ExecStartPre = lib.mkAfter [ "+${syncCommunity}" ];
      # The module binds the library read-only; sceneRename needs to rename files.
      BindReadOnlyPaths = lib.mkForce [ ];
    };
  };

  # Group-writable for stash so it can rename files (owner stays liperium).
  systemd.tmpfiles.rules = [ "z ${libraryPath} 2775 liperium ${cfg.group} - -" ];

  shuttle.sites.stash = {
    host = "stash.mur.mattysgervais.com";
    exposure = "internal";
    upstream = "127.0.0.1:${toString cfg.settings.port}";
    homer = {
      enable = true;
      name = "Stash";
      group = "Media";
      order = 70;
      subtitle = "Media organizer";
      icon = "stash";
    };
    monitor.enable = false;
  };
}
