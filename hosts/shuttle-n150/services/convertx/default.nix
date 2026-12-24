{ pkgs, ... }:
{
  # ConvertX (hardcoded to port 3000)
  systemd.services.convertx = {
    description = "ConvertX file converter";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    environment = {
      ALLOW_UNAUTHENTICATED = "true";
    };
    serviceConfig = {
      ExecStart = "${pkgs.convertx}/bin/convertx";
      Restart = "on-failure";
      DynamicUser = true;
      StateDirectory = "convertx";
      WorkingDirectory = "/var/lib/convertx";
    };
  };

  shuttle.sites.convertx = {
    host = "convertx.mattysgervais.com";
    exposure = "public";
    ssoGroups = [
      "admins"
      "family"
      "friends"
    ];
    upstream = "127.0.0.1:3000";
    homer = {
      enable = true;
      group = "Cloud & Tools";
      order = 40;
      subtitle = "File converter";
      icon = "convertx";
      iconFormat = "png"; # no svg in dashboard-icons
    };
    monitor.name = "ConvertX";
  };
}
