{ inputs, pkgs, ... }:
{
  # Create symlink for Caddy to serve ml-production-website
  systemd.tmpfiles.rules = [
    "L+ /var/lib/ml-production-website - - - - ${
      inputs.ml-production-website.packages.${pkgs.stdenv.hostPlatform.system}.default
    }"
  ];

  shuttle.sites.ml-production-website = {
    host = "ml-production.com";
    exposure = "public";
    extraConfig = ''
      root * /var/lib/ml-production-website
      file_server
      try_files {path} /index.html
    '';
    monitor = {
      name = "ML-Production";
      acceptedStatusCodes = [ "200-299" ];
      expiryNotification = false;
    };
  };
}
