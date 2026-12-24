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

  # id.mattysgervais.com resolves to this machine, and Nextcloud refuses to
  # contact local addresses. Allow it for this app's requests only (it contacts
  # just the admin-configured provider), not with allow_local_remote_servers,
  # which would let every user point Nextcloud at the LAN.
  user_oidc = pkgs.runCommand "nextcloud-app-user_oidc-local" { } ''
    cp -r ${ncApps.user_oidc} $out
    chmod -R u+w $out
    substituteInPlace $out/lib/Helper/HttpClientHelper.php \
      --replace-fail 'newClient()->get($url, $options)' \
        "newClient()->get(\$url, ['nextcloud' => ['allow_local_address' => true]] + \$options)" \
      --replace-fail 'newClient()->post($url, $options)' \
        "newClient()->post(\$url, ['nextcloud' => ['allow_local_address' => true]] + \$options)"
    rm -f $out/appinfo/signature.json # no longer matches the patched file
  '';
in
{
  services.nextcloud = {
    extraApps = { inherit user_oidc; };
    # Existing accounts only, and leave their name/email/quota alone.
    settings.user_oidc.auto_provision = false;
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
