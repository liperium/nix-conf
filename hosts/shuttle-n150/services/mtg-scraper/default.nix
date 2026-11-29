{ config, inputs, ... }:
{
  imports = [
    inputs.mtg-card-scraper.nixosModules.default
  ];

  services.mtg-scraper = {
    enable = true;
    port = 8501;
    address = "0.0.0.0";
    openFirewall = false; # only reached through Caddy
  };

  shuttle.sites.mtg-scraper = {
    host = "mtg.mattysgervais.com";
    exposure = "public";
    auth = true;
    upstream = "127.0.0.1:${toString config.services.mtg-scraper.port}";
    homer = {
      enable = true;
      group = "Public";
      order = 70;
      subtitle = "Card prices";
      icon = "magic-the-gathering";
      tag = "app";
    };
    monitor.name = "MTG Scraper";
  };
}
