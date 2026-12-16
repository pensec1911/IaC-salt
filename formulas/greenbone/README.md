# greenbone formula

[Greenbone Community Edition](https://greenbone.github.io/docs/latest/22.4/container/) — the
OpenVAS scanner, gvmd and the GSA web UI — on its own VM `greenbone` (.32, pve01, 6 GB / 4 cores /
80 GB). Containers are Quadlet units via `formulas/podman`; layout from upstream's `compose.yaml`.
Salt installs and feeds the stack; **scans are set up and run by hand in GSA** (targets, tasks,
schedules, credentials). Finished reports of any task are announced on ntfy topic `alerts-scan`.
Depends on `podman`; no `users` account (see "Containers").

## What it manages

- `greenbone.config` — `/opt/greenbone/{secrets,scripts,state,dump}`, the GMP admin password and
  ntfy token as 0600 files (from pillar, empty = notifications skipped), `scripts/config.json`
  (ntfy target), the notify script.
- `greenbone.container` — network `greenbone`, the long-running containers, and four one-shot
  `podman run --rm` steps (below).
- `greenbone.feed` — `greenbone-feed-sync.{service,timer}` (daily 12:00 Berlin) and a first sync
  started in the background on the first apply.
- `greenbone.notify` — `/usr/local/sbin/greenbone-gmp notify` (one-shot gvm-tools container on gvmd's
  socket) and `greenbone-notify.timer`: every 15 min, finished reports → ntfy.

## Containers

| Container | What |
|---|---|
| `redis-server` | scanner's queue/KB, a unix socket in a volume |
| `pg-gvm` | gvmd's Postgres 17 (socket + data volumes) |
| `gvmd` | the manager (GMP socket) |
| `gsa` + `gsad` + `nginx` | web UI: static files, API daemon, nginx with the TLS config `gvm-config` generated. HTTPS :443 (self-signed; Caddy on edge proxies it with `tls_insecure`) |
| `openvasd` | Notus scanner (name = the host name in `openvas.conf`) |
| `ospd-openvas` | the OpenVAS scanner (NET_ADMIN/NET_RAW, seccomp/AppArmor unconfined — like upstream) |

One-shots, `podman run --rm`, marker file per image digest in `/var/lib/greenbone-init`
(rerun only after an image bump): `pg-gvm-migrator` (stops gvmd + pg-gvm first), `gpg-data`,
`configure-openvas` (`files/configure-openvas.sh` = upstream's inline script), `gvm-config`.

**Differences from upstream's compose file** (all in `map.jinja`'s header): no data containers (a
feed-sync timer instead — data containers ship a snapshot frozen at image build), no `openvas`
log tail, no always-on `gvm-tools`, **`userns host`** (a dozen containers share volumes and
sockets with files owned by the images' own uids; per-container user namespaces can't work for
that) with the Podman default capability set, writable root fs and `no_new_privileges` off.
Tighten per container through `greenbone:lookup:podman:<name>` once it runs.

## Scans

Not managed by Salt. In GSA: Configuration → Targets/Credentials, Scans → Tasks (+ schedule).
Keep scheduled scans out of 02:00–06:00 Berlin (backups, restore test, reboots; capacity.md rule 4).

Current setup (set up in GSA 2026-12-16; all times Berlin, all outside the 02:00–06:00 window):

| Task | Config | Target | Schedule |
|---|---|---|---|
| `hosts-daily` | Host Discovery | `lan-hosts` | daily 20:00 |
| `services-monthly` | Discovery | `lan-all-ports` | 1st Saturday, 08:00 |
| `vuln-unauth-monthly` | Full and fast | `lan-all-ports` | 2nd Saturday, 08:00 |
| `vuln-auth-weekly` | Full and fast | `linux-minions` | Sundays, 08:00 |

Targets: `lan-hosts` = 192.168.178.0/24, IANA TCP ports; `lan-all-ports` = same range, all 65535 TCP +
Nmap top 100 UDP; `linux-minions` = .22–.32, IANA TCP, SSH credential `ssh-key` (login `gvm-scan`).
Excluded: **.21 (LG TV)** everywhere — it accepts connections but never answers, so web NVTs run
into their 320–1200 s timeouts and the scan sat at 97 % for hours; **.1 (FRITZ!Box)** from `lan-all-ports`
(router/DHCP/NTP for every minion, too risky for a full scan). A target can only be edited while no task
with reports uses it; otherwise clone it. No CVE-only config exists in CE (use the CVE filter on
`vuln-auth-weekly`); compliance policies (PCI/ISO) are in the paid feed, none built yet. The
`openvasd` log warns hourly "Bad signature … sha256sums.asc" — harmless for scans.

### Authenticated scans (Linux minions)

`pillar/GLOBAL.sls` adds the account `gvm-scan` on **every** minion once OpenBao holds
`greenbone/scan` → `public_key` (empty = no account, nothing fails). The account is unprivileged:
no sudo, no password, SSH key only. Greenbone's Linux local security checks only read the package
database (`dpkg -l`, `uname`, `/etc/os-release`), which needs no root.

Setup, in order:

1. Key pair (on your workstation, then delete the local copy):
   `ssh-keygen -t ed25519 -N '' -C gvm-scan -f /tmp/gvm-scan`
   `bao kv put -mount=homelab greenbone/scan public_key=@/tmp/gvm-scan.pub private_key=@/tmp/gvm-scan`
2. Network: nothing to do — `fw_common` in IaC-opentofu `firewall.tf` already allows SSH from the
   whole LAN on every VM (checked from greenbone: port 22 open on all minions incl. cloud-edge).
3. `/deploy all` (creates the account everywhere; `salt-minion-enforce` does the rest within the hour).
4. GSA → Configuration → Credentials → New: type *Username + SSH Key*, name `gvm-scan`, username
   `gvm-scan`, upload the private key (paste from `bao kv get -field=private_key -mount=homelab greenbone/scan`).
5. Targets: the minion IPs (inventory.md), SSH credential `gvm-scan`, port 22. Keep non-Linux hosts
   (FRITZ!Box, Proxmox, TrueNAS, OpenBao) in a separate unauthenticated target.
6. Task: scan config *Full and fast*, schedule outside 02:00–06:00 Berlin. Compare the first report
   against an unauthenticated run: "authenticated" shows up as *Package Checks* /
   *Local Security Checks* results; if absent, the login failed (see the host's *SSH Login* result).

Rotate: new key pair, same `bao kv put`, replace the GSA credential, deploy.

What a scan from this VM sees: the Proxmox firewall (IaC-opentofu `firewall.tf`) drops inbound on
every Tofu VM except its rule list, so app ports open only for edge/monitoring are invisible — the
view of a LAN attacker. The FRITZ!Box, Proxmox, TrueNAS and OpenBao are unfiltered. *Full and fast*
can upset fragile IoT devices.

## ntfy

`notify.py` announces each finished (Done/Stopped/Interrupted) report once, as a POST to
`alerts-scan` with the token of the write-only ntfy user `greenbone` (formulas/ntfy README):
title `Greenbone: <task name>`, body counts high/medium/low plus the worst 8 findings; priority
5/4/3/2 by the highest CVSS (≥9 / ≥7 / ≥4 / below), a stopped scan is high priority. Tasks you start by hand are announced too. The first
run only records existing reports. Not a real-time alert: at most 15 min after the scan ends.
Alertmanager is not involved (a scan finding isn't an outage); `alerts-scan` is a separate topic
to keep it out of the pager.

## OpenBao

| Path | Keys |
|---|---|
| `greenbone/admin` | `password` — the gvmd `admin` login (GSA and GMP) |
| `ntfy/greenbone` | `password_hash` (bcrypt of a throwaway password), `token` (`tk_` + 29 chars) — same recipe as `ntfy/alertmanager` in formulas/ntfy README |

```sh
bao kv put -mount=homelab greenbone/admin password="$(openssl rand -base64 24)"
PW=$(openssl rand -base64 24); bao kv put -mount=homelab ntfy/greenbone password_hash="$(htpasswd -nbBC 10 '' "$PW" | tr -d ':\n')" token="tk_$(openssl rand -hex 15 | cut -c1-29)"; unset PW
```

## Manual steps (order)

1. **Tofu**: `IaC-opentofu` `vms/greenbone` (VM 111, pve01, 6 GB) + firewall rule — user applies.
   Then the usual new-minion path: accept the key, `/deploy greenbone`.
2. **Secrets**: the two `bao kv put` above, before or after the first apply (missing = skipped).
3. **First apply** pulls ~13 images (several GB) and starts a background feed sync
   (`journalctl -u greenbone-feed-sync -f`, the first run takes long); gvmd then loads the feed
   (`podman logs gvmd`: "Updating SCAP info succeeded", "Updating CERT info succeeded"; ospd-openvas:
   "Finished loading VTs") — minutes to hours. Until then gvmd restarts.
4. **gvmd admin password** (upstream creates `admin`/`admin` — change it at once, security-critical
   so not automated): `ssh greenbone`, then
   `sudo podman exec -u gvmd gvmd gvmd --user=admin --new-password="$(…value from OpenBao greenbone/admin…)"`
   (single-quote it if it contains `$`). The same password is what `notify` logs in with.
   **Then `systemctl restart gvmd`** — until then gvmd still accepts the old one (`admin`/`admin`)
   next to the new. Check: log in to GSA with the old password, it must fail. Without the new
   password `greenbone-notify` fails every 15 min with "Authentication failed".
5. **ntfy**: apply jellyfin (ntfy gets the `greenbone` user), then greenbone (token file, notify
   timer). Phone: subscribe to `alerts-scan` (ntfy README).
6. Make your first target + task in GSA and start it. A full /24 takes an hour or more at 6 GB
   RAM; watch `podman stats` and the node.

## Gotchas

- **Feed sync**: the `greenbone-feed-sync` tool's python wrapper grows to 5+ GB on the nasl feed
  (OOM on this 6 GB VM; rsync itself needs ~10 MB), so `feed.sls` runs rsync directly for nasl. The
  image entrypoint drops to the `gvm` user, which can't write the root-owned named volumes, so
  the other types run the tool as root with `--entrypoint greenbone-feed-sync --user root --group root`.
- A first sync, or a failed one, shows as `greenbone-feed-sync.service` failed; the marker
  `/var/lib/greenbone-init/feed-synced` is only written by a complete run.
- gvmd imports SCAP/CERT data for a while after the sync (`podman logs gvmd`); don't reboot the VM
  in that time.

## Updating

Images are pinned by digest of their rolling tag (`stable@sha256:…`); Renovate skips this registry
and Trivy doesn't see the pins (not the two-line `image`/`tag` shape). To bump: look up the new
index digest (`curl -sI -H "Authorization: Bearer $(curl -s "https://registry.community.greenbone.net/service/token?service=harbor-registry&scope=repository:community/<image>:pull" | jq -r .token)" -H 'Accept: application/vnd.oci.image.index.v1+json' https://registry.community.greenbone.net/v2/community/<image>/manifests/stable | grep -i docker-content-digest`),
edit `map.jinja`, read Greenbone's release notes, deploy. The one-shots rerun on their own; the
Postgres migrator stops gvmd + pg-gvm before it touches the data. Bump all `stable` images
together — upstream tests them as a set.

## Unverified until the first deploy

Written from upstream's compose file without a container runtime at hand. Check on the first run:
`systemctl --failed`, `journalctl -u gvmd -u pg-gvm -u ospd-openvas`; that
`greenbone-feed-sync`'s default destinations match the compose mount points (`feed.sls`); that `gvm-tools` has `python3` with python-gvm
(`greenbone-gmp notify`); file ownership in the volumes after the feed sync (the sync runs as
root, gvmd/ospd as `gvm`).

## Backup

`pillar/backup.sls`: a `pg_dump` of gvmd's database (targets, tasks, results, users; **without** the
`scap`/`scap2`/`cert` schemas — the NVD feed is ~25 GB and gvmd rebuilds it) and gvmd's
data volume. Feeds, plugins, images are re-fetchable.

## Pillar

See `pillar.example.sls`. Real values in `pillar/greenbone.sls`.
