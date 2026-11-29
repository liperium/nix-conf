# nix-conf

My NixOS configuration for a gaming desktop, a Framework laptop and an Intel N150 home server.

All three hosts share one flake, reusable system modules and Home Manager configuration. I like modules that declare their own dependencies so they're easy to reuse across hosts. Hardware and machine-specific settings stay under `hosts/`.

Nixpkgs and Home Manager track 26.05, with exact revisions pinned in [`flake.lock`](flake.lock). An unstable package overlay is available as `pkgs.unstable.*`.

This is a personal configuration: it includes hardware-specific settings, encrypted secrets and private flake inputs. Reusing it requires adapting those pieces; see [Secrets and SSH](docs/secrets-and-ssh.md).

## Hosts

All three hosts use `x86_64-linux`.

| Host | Machine | Desktop |
|------|---------|---------|
| [battleship](hosts/battleship/) | Gaming desktop | Niri |
| [frigate](hosts/frigate/) | Framework laptop (LUKS) | Niri |
| [shuttle-n150](hosts/shuttle-n150/README.md) | Intel N150 home server | Headless |

## Finding your way around

| Path | What's in it |
|------|--------------|
| [`flake.nix`](flake.nix) | Inputs and hosts. `mkHost` connects each host to Home Manager and sops. |
| [`hosts/`](hosts/) | Machine-specific configuration. Each host's `modules.nix` selects system modules; `hardware-configuration.nix` describes its hardware. |
| [`modules/default.nix`](modules/default.nix) | Shared system configuration: Nix, networking, users, shell, Git, SSH and sops. |
| [`modules/desktop/`](modules/desktop/) | Desktop environment, applications, gaming, development tools and peripherals. |
| [`modules/hardware/`](modules/hardware/) | Reusable SSD, Btrfs and dual-boot configuration. |
| [`modules/secrets/`](modules/secrets/) | Encrypted secrets; recipient rules live in [`.sops.yaml`](.sops.yaml). |
| [`home/`](home/) | Home Manager profiles and application configuration. `console.nix` is shared; `niri.nix` imports the desktop profile and Niri configuration. |
| [`hosts/shuttle-n150/services/`](hosts/shuttle-n150/services/) | Server services and the shared options that connect them. |
| [`templates/`](templates/) | Development environment templates for Python, Rust/Bevy and Java. |
| [`scripts/`](scripts/) | Repository tooling, including the update app. |

To change which features a machine uses, start with its `hosts/<host>/modules.nix`. To change a feature, follow that import to its module. Feature modules declare their own requirements even when another module enables the same dependency.

## Desktop setup

Both desktops run Niri with Noctalia and Catppuccin mocha/mauve theming. Home Manager configures Fish, Helix, Zellij, Foot and the desktop applications. The profile chain is [`home/niri.nix`](home/niri.nix) → [`home/desktop.nix`](home/desktop.nix) → [`home/console.nix`](home/console.nix).

System modules add gaming, virtualisation, printers, KDE Connect and development environments, including the private Mapgears tooling. Each host selects its own combination. Both desktops use the shuttle's [Attic cache](modules/desktop/attic.nix) and push local builds to it so the other machine can reuse them.

## Home server

The shuttle runs media services (Jellyfin, Immich, Stash and the arr stack), storage (Nextcloud and Samba), home and network services (Home Assistant, AdGuard Home, UniFi and WireGuard), plus game servers and personal applications. Services use native NixOS modules or containers.

Each service declares its requirements beside its configuration:

| Declaration | Shared configuration uses it for |
|-------------|---------------------------------|
| `shuttle.sites` | Caddy vhosts, Uptime Kuma monitors and optional Homer tiles |
| `shuttle.backup` | Backup paths, exclusions, SQLite snapshots and restore handling |
| `networking.firewall.*` | Required open ports |

See [Jellyfin](hosts/shuttle-n150/services/jellyfin/default.nix) for a complete example. The [server guide](hosts/shuttle-n150/README.md) covers networking, monitoring, security, backups and recovery.

## Everyday workflow

Run these commands from the repository root. I update every couple of weeks, whenever I feel like it.

```sh
# Update flake inputs and container image digests, then review the changes.
nix run .#update
git diff

# Or update only the container image digests.
nix run .#update -- --images
```

After reviewing changes, rebuild manually on the target machine. Replace `battleship` with `frigate` or `shuttle-n150` as appropriate:

```sh
sudo nixos-rebuild switch --flake .#battleship
```

To sync another machine, pull the reviewed changes there and rebuild its host configuration. Previous system generations remain available from the boot menu for rollback.

For a project with its own development shell, enable direnv from that project's directory:

```sh
echo "use flake" >> .envrc
direnv allow
```

## Secrets and private inputs

Hosts decrypt secrets with age identities derived from their SSH host keys. On the desktops, sops fetches my personal editing key from Bitwarden through `rbw`. Preserve host keys across reinstalls or update the secret recipients.

Private GitHub inputs use an encrypted access token; private Mapgears SSH inputs use my SSH agent. The [Secrets and SSH guide](docs/secrets-and-ssh.md) covers setup, editing secrets, credentials and recovery keys.

## Documentation

- [Shuttle server guide](hosts/shuttle-n150/README.md)
- [Secrets and SSH](docs/secrets-and-ssh.md)
- [Restore runbook](hosts/shuttle-n150/services/backup/RESTORE.md)
- [Backup architecture](hosts/shuttle-n150/services/backup/ARCHITECTURE.md)
- [Disaster-recovery test VM](hosts/shuttle-n150/dr-vm.nix)
- [Troubleshooting](docs/troubleshooting.md)
