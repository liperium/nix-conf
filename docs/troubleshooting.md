# Troubleshooting

[Back to the repository overview](../README.md)

Run repository commands from the repository root. Host selection and the normal update workflow are covered in the [README](../README.md#everyday-workflow).

## Nix evaluation and packaging

| Need | Command or location |
|------|---------------------|
| Identify the checked-out commit | `git rev-parse HEAD` |
| Supply a temporary hash while packaging | `lib.fakeHash`; replace it with the hash reported by the build |
| Bypass a stale evaluation cache | Add `--option eval-cache false` to the Nix command |
| Find configured binary caches and public keys | [`flake.nix`](../flake.nix), [`modules/default.nix`](../modules/default.nix) and [`modules/desktop/attic.nix`](../modules/desktop/attic.nix) |

For a cache-key error, check that the substituter URL and signing key match the intended cache. Keep persistent cache settings in the corresponding Nix configuration.

## Private input authentication

For GitHub token setup and SSH agent requirements, see [private flake inputs](secrets-and-ssh.md#private-flake-inputs). If an SSH input fails with `Permission denied`, check that the agent has the right key with `ssh-add -l`. Reattached Zellij sessions on the shuttle can retain a dead forwarded-agent socket; reconnect over SSH.

## Frigate CPU governor

```sh
cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor
```

## Server incidents and recovery

- [Reliability settings](../hosts/shuttle-n150/reliability.nix): hardware watchdog, panic reboot and journal limits.
- [Memory settings](../hosts/shuttle-n150/memory.nix): memory and OOM configuration.
- [Restore runbook](../hosts/shuttle-n150/services/backup/RESTORE.md): restoring service data from the off-site backup.
