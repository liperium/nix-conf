{ lib, ... }:
{
  # Off-site backup (see ../backup). The volume is bind-mounted into the container.
  shuttle.backup =
    let
      volume = "/var/lib/docker/volumes/home-assistant/_data";
    in
    {
      paths = [
        volume
        "/var/lib/matter-server"
      ];
      sqlite = {
        "home-assistant_v2.db" = "${volume}/home-assistant_v2.db";
        "zigbee.db" = "${volume}/zigbee.db";
      };
      exclude = [
        "${volume}/home-assistant_v2.db*" # snapshotted into the dumps dir instead
        "${volume}/zigbee.db*"
        "${volume}/backups"
        "${volume}/tts"
        "${volume}/deps"
      ];
      units = [
        "docker-homeassistant"
        "matter-server"
      ];
    };

  # Google Assistant service account, referenced from HA's configuration.yaml
  # as `!include SERVICE_ACCOUNT.json`. Bind-mounted into the container below.
  # Owned by root now that the native `hass` user no longer exists.
  sops.secrets."hass-google-service-account.json" = {
    sopsFile = ../../../../modules/secrets/hass-google-service-account.json;
    format = "binary";
    path = "/var/lib/hass/SERVICE_ACCOUNT.json";
    owner = "root";
  };

  # Home Assistant (podman container).
  # Config lives in the `home-assistant` podman volume (/config). Restore your
  # backup there and re-run onboarding as needed.
  # Backend (docker) is set globally by the invoice-ninja module; inherit it.
  virtualisation.oci-containers = {
    containers.homeassistant = {
      # Pinned by digest in ../../images.json; `nix run .#update` bumps it.
      image = (import ../../images.nix { inherit lib; }).home-assistant;
      autoStart = true;
      volumes = [
        "home-assistant:/config"
        # Google Assistant service account (managed by sops), read-only.
        "/var/lib/hass/SERVICE_ACCOUNT.json:/config/SERVICE_ACCOUNT.json:ro"
      ];
      environment.TZ = "America/Montreal";
      extraOptions = [
        # Use the host network namespace so device discovery (SSDP/mDNS) works.
        "--network=host"
        # Pass USB devices (e.g. Zigbee/Z-Wave dongles) into the container.
        # A device that doesn't exist blocks startup, so uncomment/adjust only
        # if the shuttle actually has one.
        # "--device=/dev/ttyACM0:/dev/ttyACM0"
        "--device=/dev/serial/by-id/usb-1a86_USB_Serial-if00-port0:/dev/ttyUSB0"
      ];
    };
  };
  services.matter-server.enable = true; # Matter wattage plugs

  # Wrong passwords and 2FA codes.
  services.fail2ban.jails.home-assistant = {
    filter.Definition = {
      journalmatch = "_SYSTEMD_UNIT=docker-homeassistant.service";
      # Only the login form: apps and Google Home retry expired tokens on their own.
      failregex = ''^\s*\S+ docker-homeassistant-start\[\d+\]: \S+ \S+ WARNING \(MainThread\) \[homeassistant\.components\.http\.ban\] Login attempt or request with invalid authentication from \S+ \(<ADDR>\)\. Requested URL: '/auth/login_flow'';
    };
    settings = {
      port = "http,https";
      maxretry = 10; # room for a family member's typos
      findtime = "30m";
      "bantime.maxtime" = "24h";
    };
  };

  shuttle.sites.home-assistant = {
    host = "hass.mattysgervais.com";
    exposure = "public";
    upstream = "127.0.0.1:8123";
    # DNS-only in Cloudflare (not proxied) so the mobile apps reach it directly.
    # Hence no Cloudflare-only check, and the cert comes from the HTTP challenge.
    cloudflareOnly = false;
    dnsChallenge = false;
    homer = {
      enable = true;
      group = "Infra";
      order = 40;
      subtitle = "Home automation";
      icon = "home-assistant";
      type = "HomeAssistant";
      proxy = {
        paths = [
          "/api/"
          "/api/config"
          "/api/states"
        ];
        # Long-lived access token (profile > Security).
        headers.Authorization = "Bearer {env.HASS_TOKEN}";
      };
    };
    monitor.name = "Home Assistant";
  };
}
