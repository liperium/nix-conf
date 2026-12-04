{ pkgs, inputs, ... }:

{
  dconf.settings = {
    "org/gnome/desktop/interface" = {
      color-scheme = "prefer-dark";
      icon-theme = "Papirus-Dark";
    };
  };

  programs.noctalia = {
    enable = true;
    systemd.enable = true;
    # Launched apps get their own systemd unit instead of living in noctalia.service's cgroup,
    # so oomd kills one app, not the shell together with the browser.
    settings.shell.launch_apps_as_systemd_services = true;
    package = inputs.noctalia.packages.${pkgs.stdenv.hostPlatform.system}.default;
  };

  home.packages = with pkgs; [
    # Screen-Toolkit plugin dependencies
    grim
    slurp
    wl-clipboard
    #(pkgs.tesseract4.override { enableLanguages = [ "eng" "fra" "spa" ]; })
    #imagemagick
    #zbar
    #translate-shell
    #wf-recorder
    inputs.ai-usagebar.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
}
