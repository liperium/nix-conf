{ config, ... }:
{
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

  services.stash = {
    enable = true;
    username = "liperium";
    passwordFile = "/zfs-data/apps/stash/secrets/password";
    jwtSecretKeyFile = "/zfs-data/apps/stash/secrets/jwt-secret";
    sessionStoreKeyFile = "/zfs-data/apps/stash/secrets/session-key";
    settings.stash = [
      {
        path = "/zfs-data/apps/stash/videos";
        excludeimage = true;
      }
    ];
  };

  shuttle.sites.stash = {
    host = "stash.mur.mattysgervais.com";
    exposure = "internal";
    upstream = "127.0.0.1:${toString config.services.stash.settings.port}";
    monitor.enable = false;
  };
}
