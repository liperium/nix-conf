{
  config,
  lib,
  pkgs,
  ...
}:
# Who visits from the internet, and who gets banned: Vector reads Caddy's access
# log and fail2ban's bans, adds the country and network of each address, and
# stores them in VictoriaLogs for the Security dashboard.
#
# Entries have `feed` = `web` or `ban`; the journal's have none. The databases
# are local files (DB-IP Lite), so no address is sent anywhere.
let
  net = config.shuttle.network;
  list = l: "[${lib.concatMapStringsSep ", " (c: ''"${c}"'') l}]";

  locate = ''
    geo = get_enrichment_table_record("country", { "ip": .ip }) ?? {}
    .country = geo.country.iso_code
    .country_name = geo.country.names.en
    asn = get_enrichment_table_record("asn", { "ip": .ip }) ?? {}
    .network = asn.autonomous_system_organization
    . = compact(.)
  '';
in
{
  services.vector = {
    enable = true;
    journaldAccess = true;
    settings = {
      enrichment_tables = {
        country = {
          type = "mmdb";
          path = "${pkgs.dbip-country-lite}/share/dbip/dbip-country-lite.mmdb";
        };
        asn = {
          type = "mmdb";
          path = "${pkgs.dbip-asn-lite}/share/dbip/dbip-asn-lite.mmdb";
        };
      };

      sources = {
        caddy = {
          type = "file";
          include = [ "/var/log/caddy/access.log" ];
        };
        fail2ban = {
          type = "journald";
          journalctl_path = "${config.systemd.package}/bin/journalctl";
          include_units = [ "fail2ban.service" ];
          current_boot_only = false;
        };
      };

      transforms = {
        web = {
          type = "remap";
          inputs = [ "caddy" ];
          drop_on_error = true;
          drop_on_abort = true;
          source = ''
            log = object!(parse_json!(string!(.message)))
            req = object!(log.request)
            peer = string!(req.remote_ip)
            ip = string(req.client_ip) ?? peer
            cloudflare = ${list net.cloudflareRanges}

            # Our own devices, and lines from before Caddy knew the real visitor.
            if (ip_cidr_contains(${list (net.internalRanges ++ [ "127.0.0.0/8" ])}, ip) ?? false) { abort }
            if (ip_cidr_contains(cloudflare, ip) ?? false) { abort }

            # No query string: it can hold tokens.
            route = "direct"
            if (ip_cidr_contains(cloudflare, peer) ?? false) { route = "cloudflare" }
            path = truncate(string!(split(string!(req.uri), "?")[0]), 200)
            status = to_string(to_int!(log.status))
            . = {
              "feed": "web",
              "timestamp": from_unix_timestamp!(to_int(to_float!(log.ts) * 1000), "milliseconds"),
              "ip": ip,
              "route": route,
              "site": downcase(string!(req.host)),
              "method": req.method,
              "path": path,
              "status": status,
              "message": status + " " + string!(req.method) + " " + string!(req.host) + path
            }
          ''
          + locate;
        };
        bans = {
          type = "remap";
          inputs = [ "fail2ban" ];
          drop_on_error = true;
          drop_on_abort = true;
          source = ''
            m = parse_regex(string!(.message), r'\[(?P<jail>[^\]]+)\] (?P<restored>Restore )?(?P<action>Ban|Unban) (?P<ip>\S+)') ?? {}
            if m.ip == null { abort } # not about a ban
            # Bans put back after a restart aren't new ones.
            if m.restored != null { abort }
            . = {
              "feed": "ban",
              "timestamp": .timestamp,
              "ip": m.ip,
              "jail": m.jail,
              "action": m.action,
              "message": string!(m.action) + " " + string!(m.ip) + " (" + string!(m.jail) + ")"
            }
          ''
          + locate;
        };
      };

      sinks.victorialogs = {
        type = "http";
        inputs = [
          "web"
          "bans"
        ];
        uri = "http://${config.services.victorialogs.listenAddress}/insert/jsonline?_stream_fields=feed&_msg_field=message&_time_field=timestamp";
        encoding.codec = "json";
        framing.method = "newline_delimited";
        healthcheck.enabled = false;
      };
    };
  };

  systemd.services.vector = {
    after = [ "victorialogs.service" ];
    wants = [ "victorialogs.service" ];
    serviceConfig = {
      SupplementaryGroups = [ "caddy" ]; # access.log
      MemoryMax = "256M";
    };
  };

  shuttle.backup.exclude = [ "/var/lib/private/vector" ]; # read positions
}
