{ pkgs, config, ... }:
{
  shuttle.zfsData.units = [ "nzbget" ];
  services.nzbget = {
    enable = true;
    group = "users";
    settings = {
      ControlPort = 6789;
      MainDir = "/zfs-data/nzb";
    };
  };
  # Download root; not auto-created by the module or the /zfs-data
  # pool itself (ZFS-mounted, no Nix-managed ownership).
  systemd.tmpfiles.rules = [
    "d /zfs-data/nzb 0775 nzbget users -"
  ];
  # Runs inside the qvpn namespace (../vpn-namespace).
  systemd.services.nzbget = {
    vpnConfinement = {
      enable = true;
      vpnNamespace = "qvpn";
    };
    after = [ "qvpn.service" ];
    requires = [ "qvpn.service" ];
  };

  # nzbget also runs in the qvpn netns; same 192.168.15.1 gateway rule applies.
  shuttle.sites.nzbget = {
    host = "nzbget.mur.mattysgervais.com";
    exposure = "internal";
    upstream = "192.168.15.1:6789";
    homer = {
      enable = true;
      name = "NZBGet";
      group = "Downloads";
      order = 60;
      subtitle = "Usenet";
      icon = "nzbget";
    };
    monitor.enable = false;
  };
}
