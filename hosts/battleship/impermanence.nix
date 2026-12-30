# Impermanence: `/` is an empty btrfs subvolume at every boot (see reset-root.nix).
#
# The original root subvolume (@) is mounted untouched on /persist. /nix, /home and the paths
# listed below are bind-mounted from it; everything else in `/` is forgotten at reboot.
#
#   Something is missing after a reboot?  It is in /old-roots/<date> (root only, 30 days). Copy
#   it to the same path under /persist and add that path to the list below.
#   What would be lost right now?         sudo find / -xdev -type f
#   Boot trouble?                         The "classic" entry has @ as `/`, like before.
#
# The login password comes from /persist/etc/impermanence/liperium.hash; `passwd` does not last.
# Before the first switch, run these from the original (classic) root:
#   sudo install -d -m 700 /etc/impermanence
#   sudo sh -c 'umask 077; getent shadow liperium | cut -d: -f2 > /etc/impermanence/liperium.hash'
{
  config,
  lib,
  inputs,
  options,
  pkgs,
  ...
}:
let
  persist = "/persist";
  passwordFile = "/etc/impermanence/liperium.hash";
  device = "/dev/disk/by-uuid/242c9ef7-3130-476a-9226-f1c5629e6f2a";
  bindFromPersist = path: {
    device = "${persist}${path}";
    fsType = "none";
    options = [ "bind" ];
    depends = [ persist ];
    neededForBoot = true;
  };
in
{
  imports = [
    inputs.impermanence.nixosModules.impermanence
    ./reset-root.nix
  ];

  options.battleship.impermanence = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Whether `/` is reset at every boot.";
  };

  config = lib.mkMerge [
    # Without the condition, `classic` would contain itself.
    (lib.mkIf config.battleship.impermanence {
      specialisation.classic.configuration = {
        battleship.impermanence = false;
        system.nixos.tags = [ "classic" ];
      };
    })

    (lib.mkIf config.battleship.impermanence {
      resetRoot = {
        enable = true;
        inherit device;
      };

      fileSystems = {
        ${persist} = {
          inherit device;
          fsType = "btrfs";
          options = [
            "subvol=@"
            "compress=zstd:1"
          ];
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
      # (sops.gnupg.sshKeyPaths follows hostKeys.)
      services.openssh.hostKeys = map (
        key: key // { path = "${persist}${key.path}"; }
      ) options.services.openssh.hostKeys.default;
      sops.age.sshKeyPaths = lib.mkForce [ "${persist}/etc/ssh/ssh_host_ed25519_key" ];

      # On the first switch the persistent subvolume is still mounted at /.
      system.preSwitchChecks.battleshipPassword = ''
        file=${passwordFile}
        if ${pkgs.util-linux}/bin/mountpoint -q ${persist}; then
          file=${persist}${passwordFile}
        fi
        if [[ ! -f "$file" ]] || ! ${pkgs.gawk}/bin/awk '
          NR != 1 || !/^\$[a-zA-Z0-9]+\$[^:[:space:]]+\$[./a-zA-Z0-9]+$/ { bad = 1 }
          END { exit (bad || NR != 1) }
        ' "$file"; then
          echo "Missing or malformed password hash in $file. See hosts/battleship/impermanence.nix." >&2
          exit 1
        fi
      '';
      users.users.liperium.hashedPasswordFile = "${persist}${passwordFile}";
    })
  ];
}
