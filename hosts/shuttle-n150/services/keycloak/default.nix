{
  config,
  lib,
  pkgs,
  ...
}:
# Identity provider (SSO). Nix only runs the server: realms, users and clients
# are managed in the admin console and live in PostgreSQL.
#
# First login: https://id.mur.mattysgervais.com/admin with the temporary admin
# from `sudo cat /run/secrets/keycloak.env`. Create a permanent admin, then
# delete the temporary one (the env vars are ignored once an admin exists).
let
  host = "id.mattysgervais.com"; # in every client's issuer URL: don't change it
  adminHost = "id.mur.mattysgervais.com";
  port = 8085;
  upstream = "127.0.0.1:${toString port}";

  assets = ../../../../home/assets;
  loginTheme =
    pkgs.runCommand "keycloak-theme-liperium" { nativeBuildInputs = [ pkgs.imagemagick ]; }
      ''
        # Browsers and Cloudflare keep these files for 30 days: use a path that
        # changes with every edit.
        version=$(basename $out | cut -c1-8)
        res=$out/login/resources/$version
        mkdir -p $res/img
        cp ${./theme/theme.properties} $out/login/theme.properties
        substituteInPlace $out/login/theme.properties --replace-fail @version@ $version
        cp -r ${./theme/resources/css} $res/css
        cp ${assets}/logo_liperium.png $res/img/logo.png
        # 5 MB PNG: far too heavy for a login page
        magick ${assets}/backgrounds/yosemite.png -resize '2560x>' -quality 80 \
          $res/img/background.webp
      '';
in
{
  services.keycloak = {
    enable = true; # database: local PostgreSQL over its socket
    # Picked per realm in the console: Realm settings > Themes > Login theme.
    themes.liperium = loginTheme;
    settings = {
      hostname = "https://${host}";
      hostname-admin = "https://${adminHost}";
      http-enabled = true; # TLS ends at Caddy
      http-host = "127.0.0.1";
      http-port = port;
      proxy-headers = "xforwarded";
      proxy-trusted-addresses = "127.0.0.1";
      cache = "local"; # single node, no clustering ports
    };
  };
  systemd.services.keycloak = {
    environment.JAVA_OPTS_KC_HEAP = "-Xms64m -Xmx512m";
    serviceConfig.EnvironmentFile = config.sops.secrets."keycloak.env".path;
  };

  # KC_BOOTSTRAP_ADMIN_{USERNAME,PASSWORD}. Not `initialAdminPassword`, which
  # would end up in the world-readable Nix store.
  sops.secrets."keycloak.env" = {
    sopsFile = ../../../../modules/secrets/keycloak.env;
    format = "dotenv";
  };

  # Off-site backup (see ../backup): the data is in the PostgreSQL dump, which
  # covers every database. Stopped on restore so its database can be replaced.
  shuttle.backup.units = [ "keycloak" ];

  # Wrong passwords and unknown users.
  services.fail2ban.jails.keycloak = {
    filter.Definition = {
      journalmatch = "_SYSTEMD_UNIT=keycloak.service";
      # Not every LOGIN_ERROR: expired pages and lost cookies are logged as one too.
      failregex = ''^\s*\S+ keycloak-start\[\d+\]: \S+ \S+ WARN +\[org\.keycloak\.events\] \([^)]*\) type="LOGIN_ERROR", realmId="[^"]*", realmName="[^"]*", clientId="[^"]*", userId="[^"]*",(?: sessionId="[^"]*",)? ipAddress="<ADDR>", error="(?:invalid_user_credentials|user_not_found|user_disabled|user_temporarily_disabled)"'';
    };
    settings = {
      port = "http,https";
      maxretry = 10; # room for a family member's typos
      findtime = "30m";
      "bantime.maxtime" = "24h";
    };
  };

  shuttle.sites = {
    keycloak = {
      inherit host upstream;
      exposure = "public";
      # Admin console and the admins' realm (master): LAN/WireGuard only. The
      # console signs in through this hostname, so master can't be blocked for all.
      extraConfig = ''
        @kc_admin {
          path /admin /admin/* /realms/master /realms/master/* /metrics /metrics/* /health /health/*
          not remote_ip ${lib.concatStringsSep " " config.shuttle.network.internalRanges}
        }
        respond @kc_admin "Access denied - internal" 403
      '';
      monitor.name = "Keycloak";
    };
    keycloak-admin = {
      inherit upstream;
      host = adminHost;
      exposure = "internal";
      homer = {
        enable = true;
        name = "Keycloak";
        group = "Infra";
        order = 81;
        subtitle = "Users & SSO";
        icon = "keycloak";
        url = "https://${adminHost}/admin/";
      };
      monitor.enable = false; # same app as id.mattysgervais.com
    };
  };
}
