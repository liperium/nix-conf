# nix-conf

My NixOS configurations: two desktops and a home server, all from one flake. I like modularity and portable files, so the layout favours "drop a module in, it works" over brevity. It can take a minute to find your way around if you're new to Nix.

Everything syncs with a `git pull` and a rebuild: if it works on one machine, it works on all of them. Pinned to nixpkgs 26.05, with `pkgs.unstable.*` (overlay in `modules/default.nix`) for when I want the newest version of something. Upgrades have never broken anything for me, and when they do, the previous generation is one reboot away.

## Hosts

| Host | Machine | Desktop |
|------|---------|---------|
| battleship | Gaming desktop | Niri |
| frigate | Framework laptop (LUKS) | Niri |
| shuttle-n150 | Intel N150 home server | Headless |

## Layout

| Path | What's in it |
|------|--------------|
| `flake.nix` | Inputs and hosts. `mkHost` wires each host with Home Manager and sops. |
| `hosts/<host>/` | Host-specific config. `modules.nix` picks the modules the host uses; `hardware-configuration.nix` is generated. |
| `hosts/shuttle-n150/services/` | One folder per server service. Each declares everything it needs (see [the shuttle](#the-shuttle-home-server)). |
| `modules/` | Drop-in system modules that work on any host: `default.nix` is the base for every machine, plus `desktop/` (Niri, gaming, dev environments, printer, KDE Connect, YubiKey, ...) and `hardware/` (SSD, Btrfs, dual boot). |
| `modules/secrets/` | sops-encrypted secrets (see [Secrets & SSH](#secrets--ssh)). |
| `home/` | Home Manager config: shell, Helix, Zellij, Niri, Noctalia, ... `console.nix` goes on every host, `desktop.nix` on the GUI ones. |
| `templates/` | Dev environment templates (Python, Rust/Bevy, Java) I want on hand anywhere. |
| `scripts/` | Flake apps, e.g. `nix run .#update`. |

## Everyday commands

```sh
sudo nixos-rebuild switch --flake ~/nix-conf#<host>   # apply
nix run .#update                                      # flake inputs + container image digests, then review `git diff`
nix run .#update -- --images                          # container images only
echo "use flake" >> .envrc && direnv allow            # dev shell from a project's flake
```

I update every couple of weeks, whenever I feel like it.

## The shuttle (home server)

`shuttle-n150` runs everything as NixOS modules or containers declared in `hosts/shuttle-n150/services/`, one folder per service: Jellyfin, Immich, Nextcloud, Home Assistant, the arr stack, AdGuard Home, Authelia, Uptime Kuma, UniFi, Stash, Attic, game servers, and a few of my own apps.

### Services declare what they need

The server follows one rule: **a service's folder says everything about it**. Nothing about a service is hand-maintained in a central list; the shared pieces are generated from these declarations.

```nix
# hosts/shuttle-n150/services/jellyfin/default.nix
shuttle.sites.jellyfin = {
  host = "jellyfin.mattysgervais.com";
  exposure = "public";                 # public | internal
  upstream = "127.0.0.1:8096";
  # auth = true;                       # put it behind Authelia
  monitor.name = "Jellyfin";
  homer = { enable = true; group = "Public"; icon = "jellyfin"; /* ... */ };
};

shuttle.backup = {
  paths = [ "/var/lib/jellyfin" ];
  exclude = [ "/var/lib/jellyfin/metadata" "/var/lib/jellyfin/transcodes" ];
  units = [ "jellyfin" ];              # stopped while a restore runs
  owners."/var/lib/jellyfin" = "jellyfin";
};

networking.firewall.allowedTCPPorts = [ /* only if it needs a port beyond Caddy */ ];
```

| Declaration | Generates |
|-------------|-----------|
| `shuttle.sites` (`services/sites.nix`) | Caddy vhosts, Uptime Kuma monitors, Homer dashboard tiles |
| `shuttle.backup` (`services/backup/options.nix`) | restic paths and excludes, SQLite snapshots, the restore script's stop/start and re-own lists |
| `networking.firewall.*` | Open ports (`security.nix` itself only opens SSH) |

Shared values (server IP, LAN and WireGuard subnets, Cloudflare ranges, the ntfy topic) live in `hosts/shuttle-n150/network.nix` as `config.shuttle.network.*`. Upstreams reference a service's own port option where its module has one, so changing a port can't break the proxy.

Adding a service is: create its folder, import it in `services/default.nix`, declare its site, backup and ports. The build fails if two sites claim the same hostname or monitor name.

### How sites are exposed

- **public** (`*.mattysgervais.com` and a couple of other domains): proxied by Cloudflare. Caddy only accepts Cloudflare's edge ranges (plus the LAN) and gets certificates with the Cloudflare DNS challenge. `auth = true` adds Authelia in front for anyone outside the LAN.
  - Nextcloud and Home Assistant are the exceptions: their DNS records aren't proxied (Cloudflare's upload limits, HA's mobile app), so they take direct traffic and use the HTTP challenge.
- **internal** (`*.mur.mattysgervais.com`): LAN and WireGuard only. Every internal site gets an IP check automatically, and a catch-all answers anything undeclared with a 404.
- On the LAN, AdGuard Home rewrites `*.mattysgervais.com` to the shuttle, so traffic stays local. Away from home, WireGuard (`10.100.0.0/24`) gets you onto the internal sites.
- qBittorrent and NZBGet run confined to a VPN network namespace (`vpn-namespace/`).

### Monitoring

Uptime Kuma checks every site with `monitor.enable` (the default). Its monitors are fully declarative: a sync step rewrites Kuma's database from the site list on every start, and anything created in the web UI is deleted on the next restart.

- **public** sites alert on [ntfy](https://ntfy.sh) after ~3 minutes down.
- **internal** sites are monitored without alerts.

ZFS (ZED) sends its alerts to the same ntfy topic.

### DNS

AdGuard Home is declarative too (`mutableSettings = false`): only the settings that differ from AdGuard's defaults are in Nix, the web UI login hash comes from sops, and changes made in the UI are lost on restart. It's the LAN's resolver, with no rate limit (an earlier per-subnet limit made the whole LAN share 20 queries per second).

### Security

- Firewall on, with ports opened per service; the LAN and WireGuard are trusted.
- fail2ban bans IPs hammering SSH, and IPs collecting 401/403/404s from Caddy (it reads Caddy's JSON access log at `/var/log/caddy/access.log`). Cloudflare edges and the LAN are never banned.
- Containers are pinned by digest in `hosts/shuttle-n150/images.json`, so a rebuild never pulls a surprise image. `nix run .#update` bumps them.

### Binary cache

The shuttle runs [Attic](https://github.com/zhaofengli/attic) at `cache.mur.mattysgervais.com`; the desktops use it as a substituter and push to it (`modules/desktop/attic.nix`).

### Backups and disaster recovery

- **Nightly off-site backup** at 03:30 with restic to Backblaze B2, encrypted client-side. Live SQLite databases are snapshotted with `.backup`, PostgreSQL and MySQL are dumped, and game-server worlds are copied out first. Results go to Home Assistant (a sensor on success, a phone notification on failure).
- **Retention**: a weekly job (Sunday 05:00) prunes to 7 daily, 4 weekly and 6 monthly snapshots, then checks the repository.
- **What isn't backed up**: anything declared in this repo (AdGuard, Uptime Kuma's monitors, the Nix cache), and regenerable bulk (thumbnails, transcodes, logs).
- **Restore**: `restic-restore-offsite` restores the latest snapshot onto a machine and re-owns everything by user name. The runbook is `hosts/shuttle-n150/services/backup/RESTORE.md`.
- **Test it**: `hosts/shuttle-n150/dr-vm.nix` builds a VM from the shuttle's own config, made safe to boot next to the real one (no LAN, no mail, no backup job, Home Assistant offline). Run it from a desktop, since it needs my personal age key (see [Disaster recovery](#disaster-recovery)).

## Secrets & SSH

The repo is public, so everything in `modules/secrets` is encrypted with [sops](https://github.com/getsops/sops) + age, and old versions stay in git history forever.

### Who can decrypt what

- **Each host** decrypts with an age key derived from its own SSH host key (`/etc/ssh/ssh_host_ed25519_key`, set in `modules/default.nix`), and only the files `.sops.yaml` encrypts to it. Shuttle gets the server secrets, both desktops get the desktop ones, frigate gets its WireGuard key.
- **My personal age key** (public key `age1n4a27…`) is a recipient on *every* file. It's what I use to edit secrets. It lives in Bitwarden only (secure note `AGE KEY`), never on disk: on the desktops, `SOPS_AGE_KEY_CMD=sops-age-key` makes sops fetch it through [rbw](https://github.com/doy/rbw) each time (`modules/desktop/default.nix`). rbw asks for the master password via pinentry when its vault is locked. Keep a second offline copy too: lose it and no secret can be edited or re-keyed again.

The host SSH keys are now sops identities: **never regenerate them**. On a reinstall, restore the old `/etc/ssh` host keys, or re-key (see below).

### Edit a secret

On a desktop:

```sh
sops modules/secrets/MY_FILE
```

rbw's config (email = my git email, pinentry-gnome3, 1 h lock) is declared with home-manager in `modules/desktop/default.nix`, so `rbw config set` won't work: change it there. One-time per desktop:

```sh
rbw login
sops-age-key | cut -c1-15   # AGE-SECRET-KEY- means it works
```

### Add a secret

1. Add a rule for the file in `.sops.yaml` first, listing the hosts that need it (plus `*personal`). Without a rule, the catch-all encrypts it to the personal key only and the host can't decrypt it at deploy.
2. Create it encrypted (from a desktop):
   ```sh
   sops modules/secrets/MY_FILE
   # or convert an existing plaintext file:
   sops encrypt --input-type INPUT_TYPE --in-place ./modules/secrets/MY_FILE
   ```
   `INPUT_TYPE`: binary, json, yaml, dotenv. Files without a known extension are binary, declare them with `format = "binary";`.
3. Declare it with `sops.secrets."name" = { sopsFile = ...; owner = ...; };` and use `config.sops.secrets."name".path`. For a `DynamicUser` service, pass it in with `LoadCredential` (see `services/adguardhome`).

### Add a host / reinstall one

```sh
ssh-to-age < /etc/ssh/ssh_host_ed25519_key.pub   # on the host: its age recipient
```

Add it under `keys:` and in the rules of `.sops.yaml`, then re-encrypt its files from a desktop:

```sh
sops updatekeys -y modules/secrets/MY_FILE
```

### Private flake inputs

My private GitHub repos are `github:liperium/...` inputs. They're fetched with a read-only fine-grained token (Contents: read on those repos only) stored in `modules/secrets/nix-access-tokens` and pulled into nix.conf with `!include`. No SSH key needed, root rebuilds included. When the token expires, make a new one and re-encrypt:

```sh
read -s -P 'token: ' t   # fish
printf 'access-tokens = github.com=%s\n' $t | sops encrypt --filename-override modules/secrets/nix-access-tokens --input-type binary --output-type binary /dev/stdin > modules/secrets/nix-access-tokens
set -e t
```

### SSH keys

- **My user key** (`~/.ssh/id_ed25519`) is shared between battleship and frigate only, with a passphrase, held by GNOME Keyring's agent (`AddKeysToAgent yes`, in `modules/desktop/default.nix`). It's the one GitHub, phorge and my other machines know.
- **Shuttle stores no personal key.** `ssh shuttle` forwards my agent, so git push etc. work from there while I'm connected (reattached zellij sessions keep a dead agent socket, so reconnect).
- **Shuttle pushes nix-conf** with its own deploy key (`~/.ssh/nixconf_deploy`, write access to this repo only, set via `core.sshCommand` in that checkout).
- **Root holds no SSH keys.** sudo keeps `SSH_AUTH_SOCK`, so rebuilds fetch the private mapgears inputs through my agent (`ssh-add` first if it says Permission denied).
- **Logins** are key-only. Authorized keys are declared in `modules/default.nix`, never in `~/.ssh/authorized_keys`.

### Disaster recovery

The personal age key in Bitwarden (or the offline copy) can decrypt and re-key everything. On a fresh machine without rbw, `SOPS_AGE_KEY_FILE=<file> sops ...` works too; delete the file afterwards.

The DR test VM (`hosts/shuttle-n150/dr-vm.nix`) reads the key from `/run/user/1000/dr-vm-age` (tmpfs). Run it from a desktop, with the steps at the top of that file:

```sh
install -d -m700 /run/user/1000/dr-vm-age; sops-age-key > /run/user/1000/dr-vm-age/keys.txt
# build + run the VM ...
rm -r /run/user/1000/dr-vm-age
```

## Cheat sheet

| Need | Command |
|------|---------|
| Current commit | `git rev-parse HEAD` |
| Hash placeholder while packaging | `lib.fakeHash` |
| Stale eval cache | add `--option eval-cache false`, or `rm -rf ~/.cache/nix` |
| "Public key is invalid" | get the key from [nix-daemon.nix](https://github.com/NixOS/nixpkgs/blob/1f949558617ebb18bbf7005c1c4dc3407d391e93/nixos/modules/services/misc/nix-daemon.nix#L806), then add `--option trusted-public-keys 'KEY'` |
| Hacking on nixpkgs | [build from a local nixpkgs](https://nixos.wiki/wiki/Nixpkgs/Create_and_debug_packages) |
| Keychron Launcher can't see the keyboard | `sudo chmod a+rw /dev/hidraw*` ([source](https://bbs.archlinux.org/viewtopic.php?id=285709)) |
