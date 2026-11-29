{ inputs, ... }:
{
  imports = [
    inputs.mtg-card-scraper.nixosModules.default
  ];

  services.mtg-scraper = {
    enable = true;
    port = 8501;
    address = "0.0.0.0";
    openFirewall = false; # firewall is disabled on shuttle-n150
  };

  shuttle.sites.mtg-scraper = {
    host = "mtg.mattysgervais.com";
    exposure = "public";
    auth = true;
    upstream = "127.0.0.1:8501";
    monitor.name = "MTG Scraper";
  };
}
