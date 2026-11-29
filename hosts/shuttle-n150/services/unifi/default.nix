{ lib, ... }:
{
  # Off-site backup (see ../backup).
  shuttle.backup = {
    paths = [ "/var/lib/unifi" ];
    exclude = [
      "/var/lib/unifi/data/db" # live MongoDB; UniFi autobackups (data/backup) are kept
      "/var/lib/unifi/log"
    ];
    units = [ "docker-unifi" ];
  };

  # UniFi Network Application (jacobalberty image, MongoDB bundled).
  # Uses host networking so L2 device discovery (SSDP/broadcast) works.
  # Caddy reverse-proxies https://unifi.mur.mattysgervais.com -> https://127.0.0.1:8443.
  systemd.tmpfiles.rules = [
    "d /var/lib/unifi 0755 root root -"
  ];
  networking.firewall = {
    allowedTCPPorts = [ 8080 ]; # device inform
    allowedUDPPorts = [
      3478 # STUN
      10001 # device discovery
      1900 # L2 discovery (SSDP)
    ];
  };
  virtualisation.oci-containers.containers.unifi = {
    # Pinned by digest in ../../images.json; `nix run .#update` bumps it.
    image = (import ../../images.nix { inherit lib; }).unifi;
    autoStart = true;
    environment = {
      TZ = "America/Montreal";
      RUNAS_UID0 = "false";
      UNIFI_UID = "999";
      UNIFI_GID = "999";
    };
    volumes = [
      "/var/lib/unifi:/unifi"
    ];
    extraOptions = [
      "--network=host"
      "--dns=1.1.1.1"
      "--dns=8.8.8.8"
    ];
  };

  shuttle.sites.unifi = {
    host = "unifi.mur.mattysgervais.com";
    exposure = "internal";
    caddyConfig = ''
      reverse_proxy https://127.0.0.1:8443 {
        transport http {
          tls_insecure_skip_verify
        }
        header_up Host {host}
        header_up X-Forwarded-Host {host}
        header_up X-Forwarded-Proto https
        header_up X-Real-IP {remote_host}
      }
    '';
    homer = {
      enable = true;
      name = "UniFi";
      group = "System";
      order = 20;
      subtitle = "Network controller";
      icon = "unifi";
      tag = "network";
    };
    monitor = {
      name = "Unifi";
      acceptedStatusCodes = [ "200-299" ];
      expiryNotification = false;
    };
  };
}
