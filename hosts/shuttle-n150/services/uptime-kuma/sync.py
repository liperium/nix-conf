"""Make Uptime Kuma's monitors, tags and notifications match a declared spec.

Runs before Kuma starts (ExecStartPre), so nothing else is writing the DB.
Everything is matched by name. Declared items are inserted or updated in
place (keeping their id and history); anything not declared is deleted, and
its heartbeats/stats go with it via ON DELETE CASCADE.

Usage: sync.py <kuma.db> <spec.json>
"""

import json
import sqlite3
import sys
from pathlib import Path

# Columns the web UI fills in on a new HTTP monitor; set them on insert so
# rows created here open cleanly in the edit form.
INSERT_DEFAULTS = {
    "type": "http",
    "method": "GET",
    "maxredirects": 10,
    "ignore_tls": 0,
    "upside_down": 0,
    "resend_interval": 0,
    "http_body_encoding": "json",
    "kafka_producer_brokers": "[]",
    "kafka_producer_sasl_options": '{"mechanism":"None"}',
    "oauth_auth_method": "client_secret_basic",
    "dns_resolve_type": "A",
    "dns_resolve_server": "1.1.1.1",
}


def log(msg):
    print(f"kuma-sync: {msg}", flush=True)


def managed_columns(m, user_id):
    return {
        "name": m["name"],
        "url": m["url"],
        "active": 1,
        "user_id": user_id,
        "interval": m["interval"],
        "retry_interval": m["retryInterval"],
        "maxretries": m["maxretries"],
        "timeout": m["timeout"],
        "accepted_statuscodes_json": json.dumps(m["acceptedStatusCodes"]),
        "expiry_notification": int(m["expiryNotification"]),
        "description": m.get("description") or "Managed by nix-conf",
        "parent": None,
    }


def upsert(db, table, key_col, key, cols, insert_extra=None):
    """Update the row(s) named `key`, or insert one. Returns the kept id."""
    ids = [r[0] for r in db.execute(
        f"SELECT id FROM {table} WHERE {key_col} = ? ORDER BY id", (key,))]
    if ids:
        keep, dupes = ids[0], ids[1:]
        sets = ", ".join(f"{c} = ?" for c in cols)
        db.execute(f"UPDATE {table} SET {sets} WHERE id = ?", (*cols.values(), keep))
        for d in dupes:
            log(f"deleting duplicate {table} '{key}' (id {d})")
            db.execute(f"DELETE FROM {table} WHERE id = ?", (d,))
        return keep
    row = {**(insert_extra or {}), **cols}
    names = ", ".join(row)
    marks = ", ".join("?" for _ in row)
    cur = db.execute(f"INSERT INTO {table} ({names}) VALUES ({marks})", tuple(row.values()))
    log(f"created {table} '{key}'")
    return cur.lastrowid


def delete_undeclared(db, table, declared):
    marks = ", ".join("?" for _ in declared) or "NULL"
    gone = db.execute(
        f"SELECT id, name FROM {table} WHERE name IS NULL OR name NOT IN ({marks})",
        tuple(declared)).fetchall()
    for row_id, name in gone:
        log(f"deleting undeclared {table} '{name}' (id {row_id})")
        db.execute(f"DELETE FROM {table} WHERE id = ?", (row_id,))


def sync(db, spec):
    row = db.execute("SELECT id FROM user ORDER BY id LIMIT 1").fetchone()
    if row is None:
        log("no admin user yet (finish setup in the web UI); skipping")
        return
    user_id = row[0]

    # Tags
    tag_ids = {}
    for name, color in spec["tags"].items():
        tag_ids[name] = upsert(db, "tag", "name", name, {"name": name, "color": color})
    delete_undeclared(db, "tag", spec["tags"])

    # Notifications
    notif_ids = {}
    for n in spec["notifications"]:
        config = {**n["config"], "name": n["name"], "isDefault": False, "applyExisting": False}
        notif_ids[n["name"]] = upsert(db, "notification", "name", n["name"], {
            "name": n["name"],
            "active": 1,
            "user_id": user_id,
            "is_default": 0,
            "config": json.dumps(config),
        })
    delete_undeclared(db, "notification", notif_ids)

    # Monitors
    names = [m["name"] for m in spec["monitors"]]
    if len(names) != len(set(names)):
        raise SystemExit("kuma-sync: duplicate monitor names in spec")
    delete_undeclared(db, "monitor", names)
    for m in spec["monitors"]:
        mid = upsert(db, "monitor", "name", m["name"], managed_columns(m, user_id), INSERT_DEFAULTS)

        db.execute("DELETE FROM monitor_tag WHERE monitor_id = ?", (mid,))
        for t in m["tags"]:
            db.execute("INSERT INTO monitor_tag (monitor_id, tag_id, value) VALUES (?, ?, '')",
                       (mid, tag_ids[t]))

        db.execute("DELETE FROM monitor_notification WHERE monitor_id = ?", (mid,))
        for n in spec["notifications"]:
            if set(n["tags"]) & set(m["tags"]):
                db.execute(
                    "INSERT INTO monitor_notification (monitor_id, notification_id) VALUES (?, ?)",
                    (mid, notif_ids[n["name"]]))

    if "statusPage" in spec:
        sync_status_page(db, spec["statusPage"])

    log(f"synced {len(names)} monitors, {len(tag_ids)} tags, {len(notif_ids)} notifications")


def sync_status_page(db, page):
    """Make the declared status page (matched by slug) list the declared groups.

    Only this page is managed; other status pages are left alone. Its groups
    are recreated each time (they hold no history).
    """
    pid = upsert(db, "status_page", "slug", page["slug"], {
        "slug": page["slug"],
        "title": page["title"],
        "description": page.get("description"),
        "published": 1,
        "search_engine_index": 0,
        "show_powered_by": 0,
    }, {"icon": "/icon.svg", "theme": "auto"})

    db.execute('DELETE FROM "group" WHERE status_page_id = ?', (pid,))
    monitor_ids = dict(db.execute("SELECT name, id FROM monitor"))
    for gw, g in enumerate(page["groups"], 1):
        if not g["monitors"]:
            continue
        cur = db.execute(
            'INSERT INTO "group" (name, public, active, weight, status_page_id) VALUES (?, 1, 1, ?, ?)',
            (g["name"], gw, pid))
        for mw, name in enumerate(g["monitors"], 1):
            db.execute(
                "INSERT INTO monitor_group (monitor_id, group_id, weight) VALUES (?, ?, ?)",
                (monitor_ids[name], cur.lastrowid, mw))
    log(f"synced status page '{page['slug']}'")


def main():
    db_path, spec_path = Path(sys.argv[1]), Path(sys.argv[2])
    if not db_path.exists():
        log(f"{db_path} doesn't exist yet (first start); skipping")
        return
    spec = json.loads(spec_path.read_text())
    db = sqlite3.connect(db_path, isolation_level=None)
    try:
        if db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='monitor'").fetchone() is None:
            log("schema not created yet; skipping")
            return
        db.execute("PRAGMA foreign_keys = ON")
        db.execute("BEGIN IMMEDIATE")
        try:
            sync(db, spec)
            db.execute("COMMIT")
        except BaseException:
            db.execute("ROLLBACK")
            raise
    finally:
        db.close()


if __name__ == "__main__":
    main()
