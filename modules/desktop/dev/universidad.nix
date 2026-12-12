{
  config,
  pkgs,
  lib,
  inputs,
  ...
}:

{
  # Zotero from Flathub: the nixpkgs one is marked insecure (Firefox ESR 140 base), so Hydra
  # never caches it and it rebuilds locally on every update.
  imports = [ inputs.nix-flatpak.nixosModules.nix-flatpak ];
  services.flatpak = {
    enable = true;
    packages = [ "org.zotero.Zotero" ];
  };

  #programs.adb.enable = true;
  services.tailscale.enable = true;
  services.tailscale.extraSetFlags = [ "--operator=liperium" ];
  users.users.liperium = {
    packages = with pkgs; [
      #teams-for-linux
      # Writing
      texliveFull
      tex-fmt
      onlyoffice-desktopeditors
      #kdePackages.okular
      #libreoffice-qt

      # cegep
      gh
    ];
    extraGroups = [
      "adbusers"
      "kvm"
    ];
  };
}
