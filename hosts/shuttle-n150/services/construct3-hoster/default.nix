{
  config,
  inputs,
  pkgs,
  ...
}:
{
  shuttle.zfsData.units = [ "construct3-hoster" ];
  systemd.services.construct3-hoster = {
    description = "Construct3 game hoster";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    environment = {
      PORT = "3010";
      PROJECTS_DIR = "/zfs-data/construct3-projects";
    };
    serviceConfig = {
      ExecStart = "${
        inputs.construct3-hoster.packages.${pkgs.stdenv.hostPlatform.system}.default
      }/bin/construct3-hoster";
      Restart = "on-failure";
      User = "liperium";
    };
  };

  shuttle.sites.construct3-hoster = {
    host = "jeux.mattysgervais.com";
    exposure = "public";
    upstream = "127.0.0.1:${toString config.systemd.services.construct3-hoster.environment.PORT}";
    monitor.name = "Jeux";
  };
}
