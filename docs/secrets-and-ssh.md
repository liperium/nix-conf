# Secrets and SSH

[Back to the repository overview](../README.md)

Commands in this guide run from the repository root unless noted otherwise.

The repo is public, so secret files in [`modules/secrets`](../modules/secrets/) are encrypted with [sops](https://github.com/getsops/sops) + age, and old versions stay in git history forever.

## Who can decrypt what

- **Each host** decrypts with an age key derived from its own SSH host key (`/etc/ssh/ssh_host_ed25519_key`, set in [`modules/default.nix`](../modules/default.nix)), and only the files [`.sops.yaml`](../.sops.yaml) encrypts to it. Shuttle gets the server secrets, both desktops get the desktop ones, frigate gets its WireGuard key.
- **My personal age key** (public key `age1n4a27…`) is a recipient on *every* file. It's what I use to edit secrets. It is stored in Bitwarden (secure note `AGE KEY`) rather than a persistent key file on the desktops: on the desktops, `SOPS_AGE_KEY_CMD=sops-age-key` makes sops fetch it through [rbw](https://github.com/doy/rbw) each time ([`modules/desktop/default.nix`](../modules/desktop/default.nix)). rbw asks for the master password via pinentry when its vault is locked. Keep a second offline copy too: losing the personal key removes the one identity intended to edit and recover every secret. Host identities can only decrypt files addressed to them.

The host SSH keys are now sops identities: **never regenerate them**. On a reinstall, restore the old `/etc/ssh` host keys, or re-key (see below).

## Edit a secret

On a desktop:

```sh
sops modules/secrets/MY_FILE
```

rbw's config (email = my git email, pinentry-gnome3) is declared with home-manager in [`modules/desktop/default.nix`](../modules/desktop/default.nix), so `rbw config set` won't work: change it there. One-time per desktop:

```sh
rbw login
sops-age-key | cut -c1-15   # AGE-SECRET-KEY- means it works
```

## Add a secret

1. Add a rule for the file in [`.sops.yaml`](../.sops.yaml) first, listing the hosts that need it (plus `*personal`). Without a rule, the catch-all encrypts it to the personal key only and the host can't decrypt it at deploy.
2. Create it encrypted (from a desktop):

   ```sh
   sops modules/secrets/MY_FILE
   # or convert an existing plaintext file:
   sops encrypt --input-type INPUT_TYPE --in-place ./modules/secrets/MY_FILE
   ```

   `INPUT_TYPE`: binary, json, yaml, dotenv. Files without a known extension are binary, declare them with `format = "binary";`.
3. Declare it with `sops.secrets."name" = { sopsFile = ...; owner = ...; };` and use `config.sops.secrets."name".path`. For a `DynamicUser` service, pass it in with `LoadCredential` (see [AdGuard Home](../hosts/shuttle-n150/services/adguardhome/default.nix)).

## Add a host / reinstall one

```sh
ssh-to-age < /etc/ssh/ssh_host_ed25519_key.pub   # on the host: its age recipient
```

Add it under `keys:` and in the rules of [`.sops.yaml`](../.sops.yaml), then re-encrypt its files from a desktop:

```sh
sops updatekeys -y modules/secrets/MY_FILE
```

## Private flake inputs

My private GitHub repos are `github:liperium/...` inputs. They're fetched with a read-only fine-grained token (Contents: read on those repos only) stored in `modules/secrets/nix-access-tokens` and pulled into nix.conf with `!include`. These GitHub inputs need no SSH key, root rebuilds included. The private Mapgears `git+ssh` inputs separately require an SSH agent with access to `proj.mapgears.com`. A fresh installation also needs GitHub credentials before the encrypted token is available through sops. When the token expires, make a new one and re-encrypt:

```fish
read -s -P 'token: ' t   # fish
printf 'access-tokens = github.com=%s\n' $t | sops encrypt --filename-override modules/secrets/nix-access-tokens --input-type binary --output-type binary /dev/stdin > modules/secrets/nix-access-tokens
set -e t
```

## SSH keys

- **My user key** (`~/.ssh/id_ed25519`) is shared between battleship and frigate only, with a passphrase, held by GNOME Keyring's agent (`AddKeysToAgent yes`, in [`modules/desktop/default.nix`](../modules/desktop/default.nix)). It's the one GitHub, phorge and my other machines know.
- **Shuttle stores no personal key.** `ssh shuttle` forwards my agent, so git push etc. work from there while I'm connected (reattached zellij sessions keep a dead agent socket, so reconnect).
- **Shuttle pushes nix-conf** with its own deploy key (`~/.ssh/nixconf_deploy`, write access to this repo only, set via `core.sshCommand` in that checkout).
- **Root holds no SSH keys.** sudo keeps `SSH_AUTH_SOCK`, so rebuilds fetch the private mapgears inputs through my agent (`ssh-add` first if it says Permission denied).
- **Logins** are key-only. Authorized keys are declared in [`modules/default.nix`](../modules/default.nix), never in `~/.ssh/authorized_keys`.

## Disaster recovery

The personal age key in Bitwarden (or the offline copy) can decrypt and re-key everything. On a fresh machine without rbw, `SOPS_AGE_KEY_FILE=<file> sops ...` works too; delete the file afterwards.

The [DR test VM](../hosts/shuttle-n150/dr-vm.nix) reads the key from `/run/user/1000/dr-vm-age` (tmpfs). Run it from a desktop, with the steps at the top of that file:

```sh
install -d -m700 /run/user/1000/dr-vm-age
sops-age-key > /run/user/1000/dr-vm-age/keys.txt
# build + run the VM ...
rm -r /run/user/1000/dr-vm-age
```

Follow the [restore runbook](../hosts/shuttle-n150/services/backup/RESTORE.md) for the restore itself. VM build and launch commands live in [`dr-vm.nix`](../hosts/shuttle-n150/dr-vm.nix).
