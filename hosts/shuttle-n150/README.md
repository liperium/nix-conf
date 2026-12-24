# Shuttle home server

[Back to the repository overview](../../README.md)

`shuttle-n150` runs native NixOS services and containers, with one folder per service under [`services/`](services/). The enabled services are listed in [`services/default.nix`](services/default.nix).

## Services declare what they need

Each service declares its own requirements alongside its configuration. Shared modules generate the proxy, monitoring, dashboard and backup configuration from those declarations.

| Declaration | Generates |
|-------------|-----------|
| [`shuttle.sites`](services/sites.nix) | Caddy vhosts, Uptime Kuma monitors and optional Homer tiles |
| [`shuttle.backup`](services/backup/options.nix) | restic paths and exclusions, SQLite snapshots, and restore stop/start and ownership lists |
| `networking.firewall.*` | Open ports; [`security.nix`](security.nix) itself only opens SSH |

See [Jellyfin](services/jellyfin/default.nix) for a complete example. Add a service by creating its folder, importing it in `services/default.nix`, and declaring its site, backup and ports as needed. Evaluation rejects duplicate site hostnames and enabled monitor names.

Shared network values (server IP, LAN and WireGuard subnets, Cloudflare ranges) live in [`network.nix`](network.nix) as `config.shuttle.network.*`. The alert topic is `config.shuttle.ntfyTopic`. Upstreams reference a service's own port option where available to keep the proxy in sync.

## Network exposure

- **Public sites** use Cloudflare by default. Caddy accepts Cloudflare edge ranges plus the LAN and obtains certificates with the Cloudflare DNS challenge. `ssoGroups` requires a Keycloak login (through oauth2-proxy) for clients outside the LAN and only lets those groups in.
- **Nextcloud and Home Assistant** accept direct traffic: their declarations disable the Cloudflare-only check and DNS challenge. This supports Nextcloud uploads and the Home Assistant mobile app without Cloudflare proxying.
- **Internal sites** (`*.mur.mattysgervais.com`) are restricted to `shuttle.network.internalRanges`: LAN, WireGuard and local service networks. Caddy generates the IP check automatically. A catch-all answers undeclared internal hosts with a 404.
- **Local DNS** in AdGuard Home rewrites `*.mattysgervais.com` to the shuttle, keeping LAN traffic local. WireGuard (`10.100.0.0/24`) provides remote access to internal sites.
- **Downloads** through qBittorrent and NZBGet are confined to the [`VPN namespace`](services/vpn-namespace/).

The proxy implementation is in [`services/caddy/`](services/caddy/); site options and defaults are in [`services/sites.nix`](services/sites.nix).

## Monitoring and DNS

[Uptime Kuma](services/uptime-kuma/) checks every site with `monitor.enable` (the default). A sync step reconciles its database with the site declarations on each start; monitors created only in the UI are removed on restart.

Public sites alert through ntfy after roughly three minutes down. Internal sites are monitored without alerts. The default accepted HTTP status range is `200–499`, so an auth wall or a 404 counts as reachable. These checks measure HTTP reachability, not full application health; sites can override `monitor.acceptedStatusCodes`.

ZFS ZED sends alerts to the same ntfy topic.

[Grafana](services/monitoring/) at `grafana.mur.mattysgervais.com` shows host and per-service resource usage (kept 90 days) searchable logs from every service and container (30 days, at most 10 GB), and fail2ban's bans. The [Security dashboard](services/monitoring/dashboards/security.json) shows on a world map where rejected requests and bans come from: [Vector](services/monitoring/visitors.nix) adds the country and network to Caddy's access log and fail2ban's bans, using local databases. Metrics go to VictoriaMetrics and the systemd journal to VictoriaLogs; the dashboard is [`shuttle.json`](services/monitoring/dashboards/shuttle.json). Log in with Keycloak (`admins` group only); if Keycloak is down, use `admin` with the password from `sops decrypt modules/secrets/grafana.env`. The history isn't backed up.

[AdGuard Home](services/adguardhome/) is declarative too (`mutableSettings = false`). Its web UI login hash comes from sops, and UI settings changes are lost on restart. It is the LAN resolver, with rate limiting disabled; a previous per-subnet limit made the LAN share 20 queries per second.

## Security and updates

The firewall is enabled, with ports opened by each service. LAN traffic is accepted and the WireGuard interface is trusted.

fail2ban protects SSH and watches Caddy's JSON access log at `/var/log/caddy/access.log` for repeated 401/403/404 responses. Sites served only through Cloudflare are stricter: 3 refused direct requests are enough. Caddy takes the visitor's address from Cloudflare's header, trusted from Cloudflare's ranges only, and passes just that one on to the apps. Cloudflare edges, LAN and WireGuard ranges are exempt from bans; for proxied requests, Caddy's TCP peer is the Cloudflare edge.

Container images are pinned by digest in [`images.json`](images.json). Run `nix run .#update` from the repository root to update flake inputs and image digests, or add `-- --images` for images alone. Review the diff before rebuilding manually.

## Binary cache

The shuttle runs [Attic](services/attic/) at `cache.mur.mattysgervais.com`. Both desktops use it as a substituter and push local builds to it through [`modules/desktop/attic.nix`](../../modules/desktop/attic.nix). Access is limited to the internal networks.

## Backups and disaster recovery

Schedules use the server's local time.

- **Nightly backup, 03:30:** restic sends encrypted backups to Backblaze B2. Preparation snapshots live SQLite databases with `.backup`, dumps PostgreSQL and MySQL, and copies game-server worlds. Results go to Home Assistant: a sensor on success and a phone notification on failure.
- **Retention, Sunday 05:00:** retain 7 daily, 4 weekly and 6 monthly snapshots, then check the repository.
- **Exclusions:** declarative configuration and regenerable data, including AdGuard settings, Kuma monitors, metrics and logs history, the Nix cache, thumbnails, transcodes and logs. Individual services declare their paths and exclusions.
- **Restore:** `restic-restore-offsite` restores the latest snapshot by default, handles service stop/start and restores ownership by user name. Follow the [restore runbook](services/backup/RESTORE.md).
- **Recovery rehearsal:** [`dr-vm.nix`](dr-vm.nix) derives a VM from the shuttle's configuration with LAN access, outgoing mail and backup jobs disabled, and Home Assistant isolated. Run it from a desktop with the personal age key; see the [recovery key guide](../../docs/secrets-and-ssh.md#disaster-recovery) and commands at the top of that file.

The [backup architecture notes](services/backup/ARCHITECTURE.md) describe the design in more detail.

## Reliability

[`reliability.nix`](reliability.nix) configures a 60-second hardware watchdog, reboot after a kernel panic, and journal size limits. [`memory.nix`](memory.nix) holds memory and OOM configuration. Comments in these files explain the incidents and tradeoffs behind the settings.
