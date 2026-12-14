#!/usr/bin/env python3
"""Announce finished scan reports on ntfy (formulas/greenbone, gvm-tools image).

Polls gvmd for reports in a final state that weren't announced yet and POSTs
one summary per report to ntfy (/<topic>, Bearer token, write-only user
`greenbone`). First run only records what exists, to not announce history.
State: /state/notified.json. Config: /scripts/config.json.
"""
import json
import os
import sys
import urllib.request

from gvm.connections import UnixSocketConnection
from gvm.protocols.gmp import Gmp
from gvm.transforms import EtreeCheckCommandTransform

cfg = json.load(open("/scripts/config.json"))
password = open("/secrets/gmp_password").read().strip()  # secret-scan: allow (reads a file)
token = open("/secrets/ntfy_token").read().strip()  # secret-scan: allow (reads a file)
STATE = "/state/notified.json"
FINAL = {"Done", "Stopped", "Interrupted"}

first_run = not os.path.exists(STATE)
seen = set() if first_run else set(json.load(open(STATE)))


def priority(top):
    # ntfy: 5 max .. 1 min
    if top >= 9.0:
        return 5
    if top >= 7.0:
        return 4
    if top >= 4.0:
        return 3
    return 2


def publish(title, body, prio, tags):
    req = urllib.request.Request(
        f"{cfg['ntfy_url'].rstrip('/')}/{cfg['ntfy_topic']}",
        data=body.encode(),
        headers={
            "Authorization": f"Bearer {token}",
            "Title": title,
            "Priority": str(prio),
            "Tags": tags,
        },
        method="POST",
    )
    urllib.request.urlopen(req, timeout=30).read()


with Gmp(UnixSocketConnection(path="/run/gvmd/gvmd.sock"), transform=EtreeCheckCommandTransform()) as gmp:
    gmp.authenticate(cfg["admin_user"], password)
    reports = gmp.get_reports(filter_string="rows=20 sort-reverse=date", details=False)
    for rep in reports.findall("report"):
        rid = rep.get("id")
        status = rep.findtext("report/scan_run_status") or ""
        if rid in seen or status not in FINAL:
            continue
        seen.add(rid)
        if first_run:
            continue
        task = rep.findtext("task/name") or "scan"
        full = gmp.get_report(
            rid, details=True,
            filter_string="rows=-1 min_qod=70 levels=chml sort-reverse=severity",
        )
        results = full.findall("report/report/results/result")
        counts = {"high": 0, "medium": 0, "low": 0}
        top = 0.0
        lines = []
        for res in results:
            sev = float(res.findtext("severity") or 0)
            top = max(top, sev)
            level = "high" if sev >= 7 else "medium" if sev >= 4 else "low"
            counts[level] += 1
            if len(lines) < 8 and sev >= 4:
                lines.append(f"{sev:4.1f} {res.findtext('host') or '?'} {res.findtext('port') or ''} {res.findtext('name') or ''}")
        head = f"{task}: {status}, {counts['high']} high / {counts['medium']} medium / {counts['low']} low"
        body = "\n".join([head] + lines + ([f"+{len(results) - len(lines)} more"] if len(results) > len(lines) else []))
        tags = "rotating_light" if top >= 7 else "warning" if top >= 4 else "white_check_mark"
        if status != "Done":
            tags, top = "x", max(top, 7.0)
        publish(f"Greenbone: {task}", body, priority(top), tags)
        print(f"announced {rid}: {head}")

os.makedirs(os.path.dirname(STATE), exist_ok=True)
json.dump(sorted(seen), open(STATE, "w"))
