{
  config,
  lib,
  pkgs,
  ...
}:
# "Login with Keycloak" next to the password login (user_oidc app). A Keycloak
# user gets the existing Nextcloud account with the same username; without one
# they are refused. Sync clients keep their own app passwords.
let
  nc = config.services.nextcloud;
  ncApps = pkgs."nextcloud${lib.versions.major nc.package.version}Packages".apps;
in
{
  services.nextcloud = {
    extraApps.user_oidc = ncApps.user_oidc;
    settings = {
      # Existing accounts only, and leave their name/email/quota alone.
      user_oidc.auto_provision = false;
      # id.mattysgervais.com resolves to this machine; Nextcloud refuses to
      # contact local addresses otherwise (user_oidc has no setting of its own).
      allow_local_remote_servers = true;
    };
  };

  # Same value as in the Keycloak client.
  sops.secrets."nextcloud/oidc-client-secret" = {
    sopsFile = ../../../../modules/secrets/nextcloud-oidc.yaml;
    key = "client_secret";
    owner = "nextcloud";
    restartUnits = [ "nextcloud-oidc-config.service" ];
  };

  # user_oidc keeps its providers in the DB, not config.php: set them with occ.
  systemd.services.nextcloud-oidc-config = {
    description = "Point Nextcloud's login at Keycloak";
    wantedBy = [ "multi-user.target" ];
    requires = [ "nextcloud-setup.service" ];
    after = [ "nextcloud-setup.service" ];
    path = [ nc.occ ];
    serviceConfig = {
      Type = "oneshot";
      User = "nextcloud";
    };
    script = ''
      nextcloud-occ user_oidc:provider Keycloak \
        --clientid=nextcloud \
        --clientsecret-file=${config.sops.secrets."nextcloud/oidc-client-secret".path} \
        --discoveryuri=https://id.mattysgervais.com/realms/home/.well-known/openid-configuration \
        --scope="openid email profile" \
        --unique-uid=0 \
        --mapping-uid=preferred_username
    '';
  };
  shuttle.zfsData.units = [ "nextcloud-oidc-config" ]; # Nextcloud's config lives on the pool
}
