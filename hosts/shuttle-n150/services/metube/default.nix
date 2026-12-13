{ config, lib, ... }:
let
  # Finished downloads land inside the Stash library; FileMonitor picks them up.
  downloadDir = "/zfs-data/apps/stash/videos/downloads";
  # Partial files stay out of the library (and out of FileMonitor's view). Same
  # dataset, so finishing a download is a rename, not a copy.
  tempDir = "/zfs-data/apps/metube/tmp";
  stateDir = "/var/lib/metube";
  port = 8081;
  stashGroup = config.services.stash.group;
in
{
  shuttle.zfsData.units = [ "docker-metube" ];

  # The image chowns -R its mounts to PUID:PGID on every start, so it must run as
  # the stash group or Stash loses write access. Pinned to the GID NixOS already
  # allocated (was dynamic) so PGID below can reference it.
  users.groups.${stashGroup}.gid = 987;

  # MeTube: paste-a-URL web UI for yt-dlp.
  systemd.tmpfiles.rules = [
    # Group stash + UMASK 002 below so Stash can rename what MeTube writes.
    "d ${downloadDir} 2775 liperium ${stashGroup} - -"
    "d /zfs-data/apps/metube 0755 liperium users - -"
    "d ${tempDir} 0755 liperium users - -"
    "d ${stateDir} 0755 liperium users - -"
  ];

  virtualisation.oci-containers.containers.metube = {
    # Pinned by digest in ../../images.json; `nix run .#update` bumps it.
    image = (import ../../images.nix { inherit lib; }).metube;
    autoStart = true;
    environment = {
      TZ = "America/Montreal";
      PUID = "1000"; # liperium
      PGID = toString config.users.groups.${stashGroup}.gid;
      UMASK = "002";
      DOWNLOAD_DIR = "/downloads";
      TEMP_DIR = "/tmp-downloads";
      STATE_DIR = "/state";
    };
    ports = [ "127.0.0.1:${toString port}:8081" ];
    volumes = [
      "${downloadDir}:/downloads"
      "${tempDir}:/tmp-downloads"
      "${stateDir}:/state"
    ];
    extraOptions = [
      "--dns=1.1.1.1"
      "--dns=8.8.8.8"
    ];
  };

  shuttle.sites.metube = {
    host = "metube.mur.mattysgervais.com";
    exposure = "internal"; # MeTube has no auth of its own
    upstream = "127.0.0.1:${toString port}";
    homer = {
      enable = true;
      name = "MeTube";
      group = "Media";
      order = 71;
      subtitle = "Downloads into Stash";
      icon = "metube";
    };
    monitor.enable = false;
  };
}
