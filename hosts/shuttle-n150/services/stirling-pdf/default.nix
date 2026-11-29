{ config, ... }:
{
  services.stirling-pdf = {
    enable = true;
    environment = { SERVER_PORT = 6666; };
  };

  shuttle.sites = {
    stirling-pdf = {
      host = "pdf.mattysgervais.com";
      exposure = "public";
      auth = true;
      upstream = "127.0.0.1:${toString config.services.stirling-pdf.environment.SERVER_PORT}";
      homer = {
        enable = true;
        group = "Public";
        order = 50;
        subtitle = "PDF utilities";
        icon = "stirling-pdf";
        tag = "tools";
      };
      monitor.name = "PDF Tools";
    };
    stirling-pdf-internal = {
      host = "pdf.mur.mattysgervais.com";
      exposure = "internal";
      upstream = "127.0.0.1:${toString config.services.stirling-pdf.environment.SERVER_PORT}";
      monitor.enable = false; # same app as pdf.mattysgervais.com
    };
  };
}
