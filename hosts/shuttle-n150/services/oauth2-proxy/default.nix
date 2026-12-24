{ config, ... }:
# Checks Keycloak logins for Caddy's forward_auth, which Keycloak can't answer
# itself. Used by every site with `ssoGroups` (see ../sites.nix); the group check
# is per site, in the `sso` snippet of ../caddy.
{
  services.oauth2-proxy = {
    enable = true;
    provider = "keycloak-oidc";
    oidcIssuerUrl = "https://id.mattysgervais.com/realms/home";
    clientID = "oauth2-proxy";
    # OAUTH2_PROXY_CLIENT_SECRET (same value as in the Keycloak client) and
    # OAUTH2_PROXY_COOKIE_SECRET.
    keyFile = config.sops.secrets."oauth2-proxy.env".path;
    httpAddress = "http://127.0.0.1:4180";
    reverseProxy = true;
    trustedProxyIP = [ "127.0.0.1" ];
    email.domains = [ "*" ]; # who gets in is decided by the groups
    cookie = {
      domain = ".mattysgervais.com"; # one login for all sites
      expire = "168h";
      # Just under Keycloak's 5 min token lifetime: disabled users and group
      # changes take effect within that time.
      refresh = "4m";
    };
    extraConfig = {
      code-challenge-method = "S256";
      skip-provider-button = true;
      # Not in the cookie: forward_auth can't hand refreshed cookies to the browser.
      session-store-type = "redis";
      redis-connection-url = "unix://${config.services.redis.servers.oauth2-proxy.unixSocket}";
    };
  };
  services.redis.servers.oauth2-proxy.enable = true; # socket only
  systemd.services.oauth2-proxy = {
    after = [
      "redis-oauth2-proxy.service"
      "caddy.service"
    ];
    wants = [ "redis-oauth2-proxy.service" ];
    # It exits while Keycloak isn't reachable yet (boot): keep retrying.
    startLimitIntervalSec = 0;
    serviceConfig = {
      RestartSec = 5;
      SupplementaryGroups = [ config.services.redis.servers.oauth2-proxy.group ];
    };
  };

  sops.secrets."oauth2-proxy.env" = {
    sopsFile = ../../../../modules/secrets/oauth2-proxy.env;
    format = "dotenv";
  };
}
