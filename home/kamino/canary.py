"""Summarise the OpenCanary honeypot log over the last N hours (default 24).

The honeypot (10.0.2.32 on coruscant, reached from the WAN through the
"Port ssh trapped" forward) writes JSON lines to a RotatingFileHandler on the
appdata share; the glob also picks up rotated files. Internal sources are the
real signal (lateral movement): Home Assistant already pushes those live through
the opencanary webhook automation, this summary is for the internet noise.

Packaged by home/kamino/canary.nix. ssh comes from PATH on purpose: the
system one honours the macOS keychain options that ~/.ssh/config may use.
"""

import argparse
import ipaddress
import json
import subprocess
import sys
import urllib.error
import urllib.request
from collections import Counter
from datetime import datetime, timedelta

HOST = "coruscant"
LOG_GLOB = "/mnt/user/appdata/opencanary/opencanary.log*"
# Free tier: no key, up to 100 IPs per batch call, HTTP only.
GEO_URL = "http://ip-api.com/batch?fields=query,country&lang=fr"
# OpenCanary logtypes for a new TCP connection (2000) and an SSH session (4000).
CONNECTION_TYPES = {2000, 4000}
TOP_IPS = 10
TOP_CREDS = 15


def read_events(since: str) -> list[dict]:
    """Return log events from a real source host, newer than `since`.

    `local_time_adjusted` is "YYYY-MM-DD HH:MM:SS.ffffff" in coruscant's local
    time, so a plain string comparison against the same prefix format is a
    chronological one. The log also holds non-JSON lines (startup banners),
    skipped on purpose.
    """
    out = subprocess.run(
        ["ssh", HOST, f"cat {LOG_GLOB}"],
        capture_output=True, text=True, check=True,
    ).stdout
    events = []
    for line in out.splitlines():
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            continue
        if event.get("src_host") and event.get("local_time_adjusted", "") >= since:
            events.append(event)
    return events


def is_private(ip: str) -> bool:
    try:
        return ipaddress.ip_address(ip).is_private
    except ValueError:
        return False


def countries(ips: list[str]) -> dict[str, str]:
    """Map public IPs to a French country name; empty on any lookup failure.

    Geolocation is cosmetic, so a down or rate-limited API must never prevent
    the summary from printing.
    """
    public = [ip for ip in ips if not is_private(ip)]
    if not public:
        return {}
    req = urllib.request.Request(GEO_URL, data=json.dumps(public).encode(), method="POST")
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            rows = json.load(resp)
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as e:
        print(f"Géolocalisation indisponible : {e}", file=sys.stderr)
        return {}
    # Failed rows (reserved ranges, quota) come back without a country field.
    return {r["query"]: r["country"] for r in rows if "country" in r}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("hours", nargs="?", type=int, default=24)
    args = parser.parse_args()

    since = (datetime.now() - timedelta(hours=args.hours)).strftime("%Y-%m-%d %H:%M:%S")
    try:
        events = read_events(since)
    except subprocess.CalledProcessError as e:
        sys.exit(f"Lecture du log sur {HOST} impossible : {e.stderr.strip() or e}")

    auth = [e for e in events if e.get("logdata", {}).get("USERNAME")]
    connections = sum(e.get("logtype") in CONNECTION_TYPES for e in events)
    internal = sorted({e["src_host"] for e in events if is_private(e["src_host"])})

    top_ips = Counter(e["src_host"] for e in events).most_common(TOP_IPS)
    geo = countries([ip for ip, _ in top_ips])

    creds = Counter(
        f"{e['logdata']['USERNAME']} / {e['logdata'].get('PASSWORD') or ''}" for e in auth
    ).most_common(TOP_CREDS)

    print(f"Depuis {since} ({args.hours}h)")
    print(f"Connexions : {connections}   Tentatives de login : {len(auth)}")
    print(f"Sources internes : {', '.join(internal) or 'aucune'}")
    print()
    print("Top IP :")
    width = max((len(str(n)) for _, n in top_ips), default=1)
    for ip, n in top_ips:
        country = "réseau local" if is_private(ip) else geo.get(ip, "?")
        print(f"  {n:>{width}}  {ip:<16}{country}")
    print()
    print("Top identifiants (user / mot de passe) :")
    width = max((len(str(n)) for _, n in creds), default=1)
    for cred, n in creds:
        print(f"  {n:>{width}}  {cred}")


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print()
        sys.exit(0)
