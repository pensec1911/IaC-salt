# hosts formula

Static name → IP entries in `/etc/hosts`, for names the LAN's DNS (FRITZ!Box) doesn't know.
Today: every `<name>.home.<domain>` route of `formulas/caddy` → `edge`, so that servers reach the
apps under the same name and certificate as browsers do (homepage status dots, blackbox probes,
OIDC back-channel calls from step 6 of the zero-trust plan). Podman containers inherit the host's
`/etc/hosts`.

## What it manages

A `file.blockreplace` block in `/etc/hosts` (state `hosts-entries`) with **one line per name**
(`<ip> <name>`) for every `hosts:lookup:entries` item; other lines are left alone. A name removed
from pillar disappears with the next apply. `hosts-<ip>-multi-name-lines` deletes any line outside
that form for a managed IP — a line with several names, e.g. the former `host.present` lines.

Why not `host.present`: it puts every name of an IP on one line, and **musl** (Alpine images such
as homepage) reads only the first 512 bytes of a `/etc/hosts` line. With ~30 routes the names past
that fell through to DNS — the `*.ilpaa.xyz` wildcard at Porkbun — and broke TLS for them (and for
every `auth: forward` route, which redirects to `auth.home…`).

**Containers copy `/etc/hosts` when they start**: a running container doesn't see a new name
until it restarts. The formula restarts only the units in `restart_units` when an entry changes
(`systemctl try-restart`; `pillar/hosts.sls`: blackbox-exporter on monitoring, homepage on
homepage) — not everything, that would bounce every database on every route change. Any other
container that has to call a new name: restart it by hand (`systemctl restart <name>`).

## Pillar

`pillar/hosts.sls` builds `entries` from `pillar/edge-routes.jinja`. See `pillar.example.sls`.

## Not covered (manual)

Hosts Salt doesn't manage (Proxmox nodes, OpenBao, TrueNAS, your workstation) need the same
lines by hand if they should use the names, or reach them through the tailnet (MagicDNS records
from Headscale).
