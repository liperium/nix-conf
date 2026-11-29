# nix-conf

My nixos configurations. I've mostly tried to keep an architecture that makes sense for me, I do love my modularity and the portability of my files, so it can feel quite hard to grasp at a glance without being familiar with Nix.

Pinned to nixpkgs 26.05, with `pkgs.unstable.*` available (overlay in `modules/default.nix`) for when I want the newest version of something. NixOs has never bricked a package, or a behavior for me as of now. (Which can always be reverted by changing back to previous state)

Currently running Niri on the desktops.

NixOs is what makes sense to me configuration wise for the Linux systems, I love being able to sync everything with a single *git pull* and then updating the system with all of my new configurations just there and ready to go without further configuration. If it works on one pc, it has worked on all my pc's for now.

The server is on NixOs too now (`shuttle-n150`): every service is declared in `hosts/shuttle-n150/services/`, containers included.

## Hosts

| Host | What |
|------|------|
| battleship | Gaming desktop (Niri) |
| frigate | Framework laptop (Niri, LUKS) |
| shuttle-n150 | Home server, headless |

## Folder structure

- home : contains all of my userspace configurations (niri + configs, helix, zellij, etc)
- hosts : contains host specific configuration, may it be certain packages, or hardware-configuration files. Each host contains a "modules.nix" which grabs them from *modules*
- modules : contains nix files with specific packages and configurations, these are made to be *drop-in* to work as-is on any host. Thus containing sometimes only packages, and sometimes additionnal configuration. They try to fit a certain purpose, so they can be moved in/out of specific hosts based on the needs.
  - `modules/secrets` : sops-encrypted secrets (see below)
- scripts : helper apps, e.g. `nix run .#update` (flake inputs + digest-pinned container images)
- templates : contains templates that I want to keep across all of my systems. Dev environments for python, rust-Bevy, java. Stuff that took a while to figure out, and I want to have on the fly.

## Updates

I update whenever, cause I've never had any problem with upgrades. Mostly every ~2 weeks.

## Secrets & SSH

The repo is public, so everything in `modules/secrets` is encrypted with [sops](https://github.com/getsops/sops) + age, and old versions stay in git history forever.

### Who can decrypt what

- **Each host** decrypts with an age key derived from its own SSH host key (`/etc/ssh/ssh_host_ed25519_key`, set in `modules/default.nix`), and only the files `.sops.yaml` encrypts to it. Shuttle gets the server secrets, both desktops get the desktop ones, frigate gets its WireGuard key.
- **My personal age key** (`~/.config/sops/age/keys.txt`, public key `age1n4a27…`) is a recipient on *every* file. It lives on the desktops only, plus an offline backup in my password manager. It's what I use to edit secrets. Shuttle doesn't have it.

The host SSH keys are now sops identities: **never regenerate them**. On a reinstall, restore the old `/etc/ssh` host keys, or re-key (see below).

### Edit a secret

On a desktop:

```sh
sops modules/secrets/MY_FILE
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
3. Declare it with `sops.secrets."name" = { sopsFile = ...; owner = ...; };` and use `config.sops.secrets."name".path`.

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

Personal age key from the password manager → `~/.config/sops/age/keys.txt` (`chmod 600`) → everything can be decrypted and re-keyed again. The DR test VM (`hosts/shuttle-n150/dr-vm.nix`) uses that key, so run it from a desktop.

## Cheat sheet for Nix stuff

commit hash : ```git rev-parse HEAD```

### Direnv

echo "use flake" >> .envrc && direnv allow

## Deving for nixpkgs

[Running and building from local nixpkgs](https://nixos.wiki/wiki/Nixpkgs/Create_and_debug_packages)

Get hashes while debugging : ```lib.fakeHash```

## Public key is invalid

1. get key from [here](https://github.com/NixOS/nixpkgs/blob/1f949558617ebb18bbf7005c1c4dc3407d391e93/nixos/modules/services/misc/nix-daemon.nix#L806)
2. add ```--option trusted-public-keys 'YOUR KEY HERE'```

## Nix cache
Attach ```--option eval-cache false``` to the command or remove the cached runs ```rm -rf ~/.cache/nix```.

## Keychron
From [here](https://bbs.archlinux.org/viewtopic.php?id=285709)
Use ```sudo chmod a+rw /dev/hidraw*``` to make hid devices writeable/readable.
Open Keychron Launcher, should work!
