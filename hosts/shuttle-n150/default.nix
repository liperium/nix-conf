# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).

{ config, pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./modules.nix
    ./services
    ./security.nix
    ./network.nix
    ./zfs-data.nix
    ./memory.nix
    ./reliability.nix
    ./container-logs.nix
  ];

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  hardware.enableAllFirmware = true; # https://wiki.nixos.org/wiki/Jellyfin n100?

  networking = {
    hostName = "shuttle-n150";
    nameservers = [
      "1.1.1.1"
      "1.0.0.1"
      "8.8.8.8"
      "8.8.4.4"
    ];
    networkmanager.enable = true;
    wireguard.enable = true;
    # interfaces.enp1s0 = {
    #   ipv4.addresses = [{
    #     address = "10.0.0.37";
    #     prefixLength = 24;
    #   }];
    # };
    # defaultGateway = {
    #   address = "10.0.0.1";
    #   interface = "enp1s0";
    # };
  };

  # ZFS
  # basics
  boot.supportedFilesystems = [ "zfs" ];
  boot.zfs.forceImportRoot = false;
  networking.hostId = "86e27f43";
  # Config
  boot.zfs.extraPools = [ "zfs-data" ];
  services.zfs.autoScrub.enable = true;
  services.zfs.zed.settings = {
    ZED_NTFY_TOPIC = config.shuttle.ntfyTopic;
  };

  # Hardware accelleration
  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver # For Broadwell (2014) or newer processors. LIBVA_DRIVER_NAME=iHD
    ];
  };
  environment.sessionVariables = {
    LIBVA_DRIVER_NAME = "iHD";
  };

  # Disaster-recovery test VM (only affects `system.build.vm`), see ./dr-vm.nix.
  virtualisation.vmVariant.imports = [ ./dr-vm.nix ];

  system.stateVersion = "25.05"; # Did you read the comment?

}
