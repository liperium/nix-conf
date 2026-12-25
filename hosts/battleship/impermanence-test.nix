# Dry run of impermanence: an extra boot entry, "impermanence-test", next to the normal one.
#
# In that entry `/` is an empty tmpfs. The real root subvolume (@) is mounted untouched on
# /persist, and only /nix, /home and the paths listed below are bind-mounted back from it.
# State that is missing from the list looks gone, but is still there under /persist.
# The normal entry does not change. Kept paths are the real ones: writes to them are real.
#
# Before the first boot, save the current password hash (it only exists in /etc/shadow, which
# starts empty in the test). From the normal system:
#   sudo install -d -m 700 /etc/impermanence
#   sudo sh -c 'umask 077; getent shadow liperium | cut -d: -f2 > /etc/impermanence/liperium.hash'
#
# In the test, list what would have been lost:
#   sudo find / -xdev -type f       # written since boot, gone on reboot
# Rebuild from the normal entry, not from the test.
{
  config,
  lib,
  inputs,
  ...
}:
let
  root = config.fileSystems."/";
  persist = "/persist";
  bindFromPersist = path: {
    device = "${persist}${path}";
    fsType = "none";
    options = [ "bind" ];
    depends = [ persist ];
    neededForBoot = true;
  };
in
{
  # `config` above is the normal system's, so the values below are derived from it.
  specialisation.impermanence-test.configuration = {
    imports = [ inputs.impermanence.nixosModules.impermanence ];

    system.nixos.tags = [ "impermanence-test" ];

    fileSystems = {
      "/" = lib.mkForce {
        device = "none";
        fsType = "tmpfs";
        options = [
          "mode=755"
          "size=4G"
        ];
      };
      ${persist} = {
        inherit (root) device fsType options;
        neededForBoot = true;
      };
      "/nix" = bindFromPersist "/nix";
      "/home" = bindFromPersist "/home";
    };

    environment.persistence.${persist} = {
      hideMounts = true;
      directories = [
        # On disk rather than in RAM: big builds land here.
        {
          directory = "/tmp";
          mode = "1777";
        }
        {
          directory = "/var/tmp";
          mode = "1777";
        }

        # System
        "/var/log"
        "/var/lib/nixos" # stable uids/gids
        "/var/lib/systemd" # timers, random seed, backlight
        {
          directory = "/root";
          mode = "0700";
        }

        # Network and devices
        {
          directory = "/etc/NetworkManager/system-connections";
          mode = "0700";
        }
        "/var/lib/NetworkManager"
        {
          directory = "/var/lib/bluetooth";
          mode = "0700";
        }
        {
          directory = "/var/lib/tailscale";
          mode = "0700";
        }
        "/var/lib/cups"
        "/var/lib/power-profiles-daemon"

        # Containers, VMs, Flatpak apps
        {
          directory = "/var/lib/docker";
          mode = "0710";
        }
        "/var/lib/libvirt"
        "/var/lib/flatpak"

        # Services
        "/var/lib/noctalia-greeter"
        "/var/lib/attic-watch-store"
      ];
      files = [ "/etc/machine-id" ];
    };

    # Read before anything could be linked into /etc: use the real files directly.
    services.openssh.hostKeys = lib.mkForce (
      map (key: key // { path = "${persist}${key.path}"; }) config.services.openssh.hostKeys
    );
    sops.age.sshKeyPaths = lib.mkForce (map (p: "${persist}${p}") config.sops.age.sshKeyPaths);
    sops.gnupg.sshKeyPaths = lib.mkForce (map (p: "${persist}${p}") config.sops.gnupg.sshKeyPaths);

    users.users.liperium.hashedPasswordFile = "${persist}/etc/impermanence/liperium.hash";
  };
}
