{ ... }:
{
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
    upstream = "127.0.0.1:9999";
    monitor.enable = false;
  };
}
