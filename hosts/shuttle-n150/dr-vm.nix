# Disaster-recovery test VM: the shuttle's own config, made safe to boot next to
# the real one. Only used by `config.system.build.vm`; never affects the host.
#
#   Run from a desktop (needs the personal age key, from Bitwarden via sops-age-key):
#   install -d -m700 /run/user/1000/dr-vm-age; sops-age-key > /run/user/1000/dr-vm-age/keys.txt
#   nix build .#nixosConfigurations.shuttle-n150.config.system.build.vm -o /tmp/dr-vm
#   NIX_DISK_IMAGE=~/dr-vm/disk.qcow2 /tmp/dr-vm/bin/run-shuttle-n150-vm
#   ssh -p 2222 root@localhost
#   rm -r /run/user/1000/dr-vm-age   # when done (tmpfs: also gone on logout/reboot)
#
# Safety: no LAN access (heat pump, UniFi APs, ...), no outgoing mail, no
# WireGuard/DDNS/ACME/VPN/torrents, no off-site backup job (it would write to
# and prune the real repository), Home Assistant without network.
# `dr-isolate` cuts the internet entirely once the restore has downloaded.
{ lib, pkgs, ... }:
let
  off = lib.mkForce false;
  # Allowed even after dr-isolate: loopback, QEMU NAT (DNS/ssh), docker networks.
  local = "127.0.0.0/8, 10.0.2.0/24, 10.200.0.0/24, 172.16.0.0/12";
  lan = "192.168.0.0/16, 10.0.0.0/8";
  guard = pkgs.writeText "dr-guard.nft" ''
    table inet drguard {
      chain output {
        type filter hook output priority 0; policy accept;
        ct state established,related accept
        oif lo accept
        ip daddr { ${local} } accept
        ip daddr { ${lan} } drop
        tcp dport { 25, 465, 587 } drop
        meta nfproto ipv6 drop
      }
      chain forward {
        type filter hook forward priority 0; policy accept;
        ct state established,related accept
        ip daddr { ${local} } accept
        ip daddr { ${lan} } drop
        tcp dport { 25, 465, 587 } drop
        meta nfproto ipv6 drop
      }
    }
  '';
in
{
  virtualisation = {
    memorySize = 6144;
    cores = 2;
    diskSize = 80 * 1024; # MiB, sparse qcow2 (full restore minus Immich photos is ~37 GiB)
    graphics = false;
    forwardPorts = [
      {
        from = "host";
        host.port = 2222;
        guest.port = 22;
      }
    ];
    # The VM has its own SSH host key, which isn't a sops recipient, so it decrypts with the
    # personal age key shared from the desktop running it. The key is written to a tmpfs dir
    # just for the run (see the usage above), never to ~/.config/sops/age.
    sharedDirectories.agekey = {
      source = "/run/user/1000/dr-vm-age";
      target = "/home/liperium/.config/sops/age";
    };
  };
  fileSystems."/home/liperium/.config/sops/age".neededForBoot = true;
  sops.age.keyFile = "/home/liperium/.config/sops/age/keys.txt";
  sops.age.sshKeyPaths = lib.mkForce [ ];
  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPaXteVeooXltzsHdBDfjwBzqLV+NGcNJ3O25ZbmIKdL"
  ];

  # Network guard, active from boot.
  systemd.services.dr-guard = {
    wantedBy = [ "multi-user.target" ];
    before = [
      "network-pre.target"
      "docker.service"
    ];
    wants = [ "network-pre.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.nftables}/bin/nft -f ${guard}";
    };
  };
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "dr-isolate" ''
      # After the download: drop everything that isn't local.
      ${pkgs.nftables}/bin/nft add rule inet drguard output ip daddr != { ${local} } drop
      ${pkgs.nftables}/bin/nft add rule inet drguard forward ip daddr != { ${local} } drop
      echo "internet cut; only loopback, QEMU NAT and docker networks remain"
    '')
  ];

  # No ZFS pool in the VM: /zfs-data is a plain directory on the VM disk.
  boot.zfs.extraPools = lib.mkForce [ ];
  services.zfs.autoScrub.enable = off;
  services.zfs.zed.settings = lib.mkForce { };

  # Never touch the real repository from the VM (the restore uses restic-offsite).
  services.restic.backups = lib.mkForce { };

  # Things that would collide with the live shuttle or reach the outside world.
  networking.wireguard.enable = off;
  networking.wireguard.interfaces = lib.mkForce { };
  networking.nat.enable = off;
  vpnNamespaces.qvpn.enable = off;
  systemd.services.qbittorrent.vpnConfinement.enable = off;
  systemd.services.nzbget.vpnConfinement.enable = off;
  services.qbittorrent.enable = off;
  services.nzbget.enable = off;
  services.ddclient.enable = off;
  services.caddy.enable = off; # no ACME requests for the real domains
  users.users.caddy = {
    isSystemUser = true;
    group = "caddy";
  }; # owns caddy.env secret
  users.groups.caddy = { };
  services.oauth2-proxy.enable = off; # needs Keycloak through Caddy
  # No Caddy in front: log in to the restored Keycloak from the desktop with
  # `ssh -p 2222 -L 8085:localhost:8085 root@localhost`, then open
  # http://localhost:8085/realms/home/account (or /admin/).
  services.keycloak.settings = {
    hostname = lib.mkForce "http://localhost:8085";
    hostname-admin = lib.mkForce null;
  };
  services.samba.enable = off;
  services.samba-wsdd.enable = off;
  services.atticd.enable = off;
  # Monitoring: history isn't backed up, so there's nothing to test.
  services.grafana.enable = off;
  services.victoriametrics.enable = off;
  services.victorialogs.enable = off;
  services.cadvisor.enable = off;
  services.prometheus.exporters.node.enable = off;
  services.journald.upload.enable = off;
  services.vector.enable = off;
  services.mtg-scraper.enable = off;
  services.matter-server.enable = off;
  # Not under test and too heavy for the VM (configs are still restored).
  services.jellyfin.enable = off;
  services.stash.enable = off;
  services.pufferpanel.enable = off;
  services.immich.machine-learning.enable = off;
  services.sonarr.enable = off;
  services.radarr.enable = off;
  services.prowlarr.enable = off;
  services.bazarr.enable = off;
  services.flaresolverr.enable = off;
  services.seerr.enable = off;
  systemd.services.construct3-hoster.enable = off;
  systemd.services.convertx.enable = off;

  # Home Assistant: no network at all (no heat pump, no Hydro-Québec login,
  # no phone notifications), and no Zigbee stick in the VM.
  virtualisation.oci-containers.containers.homeassistant.extraOptions = lib.mkForce [
    "--network=none"
  ];
}
