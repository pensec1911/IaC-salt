# Known issues / open work

Remove an entry once fixed (the fix lives in git history).

## Network

- **FRITZ!Box DHCP hands out addresses in the static VM range .20–.31.** An Arcadyan device
  (MAC `6C:15:DB:16:0A:B2`) took .21 twice (2026-11-27, 2026-11-30): ARP on the LAN pointed .21
  at it, so SSH to docs timed out, the Salt publish channel dropped ("Not connected") and edge
  hit the wrong host — while everything docs sends out kept working. docs moved to .26
  (2026-11-30). Fix for good: DHCP range in the FRITZ!Box outside .20–.31 (e.g. .100–.200).
  Check: `ip neigh show 192.168.178.<n>` on pve01 must show the VM's MAC (`qm config <id>`).

## Backup gaps

- **OpenBao's unseal key sits on its own host** (auto-unseal drop-in
  `openbao.service.d/unseal.conf`, single Shamir share). Accepted for unattended restarts; the
  host must never be backed up as a whole together with the Raft snapshot
  (formulas/openbao-snapshot) — snapshot + key = every secret in plaintext. Key copy in the
  password manager.

## Podman migration (2026-11-12) — follow-ups

- **Docker is still installed on the five container hosts** (stopped, disabled; old containers
  and images in `/var/lib/docker`, ~1.6–4 GB each) — the rollback path. Purge by hand once the
  hosts ran a while on Podman: formulas/podman README "Migration from Docker", step 3.
- **Hardening opt-outs** (map.jinja `podman` keys, reason in each comment): writable root for
  forgejo (deploy source — try read-only with a manual apply), gluetun, flaresolverr (Chromium
  profile), the LinuxServer images (s6 init) and both postgres; dind privileged in the host user
  namespace. Each is worth a try with a manual apply when there's time.
- **`UserNS=auto` keeps a full ID-mapped copy of an image per user-namespace range**
  (seen 2026-12-13 on monitoring: 16.6 GB of copies vs 4 GB of images; grafana-oss 11.6.5 alone
  11 copies, 7.4 GB). containers/storage chowns a copy of the image's layers whenever a
  container starts in a range it has no copy for yet, and lists it under the image's
  `mapped-layers` (`/var/lib/containers/storage/overlay-images/images.json`). The copies only go
  away with the image, so a day of bumps plus restarts fills the disk until the weekly
  `podman-prune` runs (`DiskFillingUp`/`DiskAlmostFull`). Freed by hand then:
  `systemctl start podman-prune.service` (91 % → 51 %). Since 2026-12-13 the apply itself prunes
  at its end (`podman-prune-after-apply`) and the host's disk guard (`podman-disk-guard.timer`,
  over 80 % every 10 min) prunes again — formulas/podman README "Disk guard". Still open: copies
  of an image that is *still running* can't be removed safely; idmapped lower layers (no copy)
  would avoid them. Read `mapped-layers` in `overlay-images/images.json` when a host's
  `podman system df` is far below `du`.
- **Downtime on a migration = image pull time**: `podman.migrate` stops Docker before the
  `<id>-image` pulls run. Irrelevant now that all hosts are migrated; matters for a new host only
  if it had Docker.
- **`salt-master:lookup:beacon_restart_services: [docker]`** is inert (no minion runs the
  service beacon). Dropping it rewrites the master's reactor config (master restart) — do it
  with a planned master apply.

## Zero-trust / edge — accepted risks and emergency access (2026-11-26)

- **Authentik is the single point of login** for every `auth: forward` route and the OIDC apps.
  Down → those names answer with errors. Emergency: the apps on their IP:port from a host the
  Proxmox firewall lets through (edge, monitoring — e.g. an SSH tunnel), or switch a VM's
  firewall off in the Proxmox UI (VM → Firewall → Options). Since 2026-12-13 the apps have no
  password login of their own: Grafana, Forgejo, NetBox, PatchMon, Healthchecks get it back by a
  pillar flip + apply (each README "Login"/"SSO" break-glass), Nextcloud via `/login?direct=1`,
  Backrest `auth_disabled: False`; the *arr apps, Bazarr and qBittorrent have none at all then
  (anyone who reaches the port is in). Lost passkey:
  `sudo podman exec -it authentik-worker ak create_recovery_key 10 <user>` on edge.
  akadmin = break-glass account, daily user `paul`.
- **No app login behind forward auth** (decided 2026-12-13, reverses 2026-11-26): Sonarr,
  Radarr, Prowlarr `External`, Bazarr auth None, qBittorrent bypasses auth for edge only,
  Backrest `auth_disabled`. The only guard besides Authentik is the Proxmox firewall (app ports
  from edge + monitoring) — switching a VM firewall off opens these UIs to the whole LAN/tailnet
  ACL. API keys stay required.
- **Caddy → Proxmox/TrueNAS/OpenBao TLS isn't verified** (`tls_insecure`, self-signed certs).
  Pinning their CAs (pve-root-ca etc.) would close it.
- **Caddy cold start** (plan F13): its image is built on edge (formulas/caddy). Gone + build
  fails (no internet, Docker Hub down) → no proxy; apps still answer on their IPs from edge/
  monitoring.
- **WireGuard/Tailscale keys** (plan F9): the gateway snippet on the PVE host
  (`/var/lib/vz/snippets`), OCI instance metadata (IMDS, readable by any local process on
  cloud-edge) and the encrypted Tofu state hold the WG private keys.
- **cloud-edge can delete its own restic repo** on the NAS (rw NFS through the tunnel; own repo
  password, but the export is shared). Append-only rest-server (roadmap) would close it.
- **Healthchecks logs in by the `X-Authentik-Email` header** (2026-11-28): password login
  is off, so Authentik down = no Healthchecks UI (break-glass: drop `REMOTE_USER_HEADER`,
  formulas/healthchecks README "Login"). Anyone who reaches jellyfin:8000 directly (edge,
  monitoring per the Proxmox firewall) could send the header themselves.
- **Seerr has no OIDC** (v3.5.2): own login (Jellyfin accounts), no forward auth (non-admin users).
- **NetBox Tofu provider stays on 5.8** (checked 2026-12-13, IaC-opentofu `~> 5.8.0`): 6.0.1 is a
  rewrite (renamed resources, state re-imports, tags by slug) and supports NetBox **4.6.8–4.6.10
  only** — we run 4.7.7; upstream's "support NetBox 4.7" PR (#1062) is still open. 5.8 is tested to
  4.6.5, so it already runs past what it knows (version warning only). Upstream put the provider
  in *maintenance mode* (2026-12-04) in favour of NetBox Labs' own provider, so the planned
  migration targets that one, not 6.x: roadmap "NetBox Labs Tofu provider". Close the Renovate
  branch `renovate/netbox-6.x` unmerged. If 5.8 breaks on a NetBox bump (e.g. 4.8), that is the
  trigger to migrate.
- **Postgres stays on 18** (Renovate `allowedVersions <19`, 2026-11-28): 19 is out, but
  authentik, NetBox and Paperless don't test it yet. A plain tag bump would not fail — the image
  initdbs an empty cluster in `/var/lib/postgresql/19/docker` next to the old `18/` dir and
  the apps start empty. Migration per service: dump with 18, move `/opt/<svc>/postgres` aside,
  bump, restore with 19, REINDEX/ANALYZE (rollback = old dir + old tag).
- **VMs need a cold start for `discard=on` and `cpu type host`** (IaC-opentofu PR #19 + #20,
  2026-12-13): without discard, fstrim never reached the thin pool (pve03 `local-lvm` 92 % at
  ~47 GB real use); without a CPU type the VMs ran as `qemu64` (no SSE4.2/AVX/AVX2 — slow
  software transcoding on jellyfin). Tofu sets both with `reboot_after_update = false`, so they
  stay pending until `qm reboot <id>` (a reboot inside the guest doesn't apply them), then
  `fstrim -av` in the guest. Done (both + trimmed): jellyfin, homepage, monitoring, edge, arrstack.
  forgejo: discard done, CPU type pending. Still both pending: gateway, wazuh, docs,
  salt-master — they pick it up at their next `qm reboot`, no hurry (pve01 `local-lvm` ~87 %
  until gateway/wazuh/docs are trimmed). Check: `grep -m1 -o -w avx2 /proc/cpuinfo`
  (nodes: i5-8500T).

## Greenbone — first scans (set up 2026-12-14)

Account `gvm-scan` (key only, no sudo) is on all 12 minions, SSH reachable from greenbone
(.32, checked); the OpenBao key pair `greenbone/scan` exists. Not done yet, all in GSA
(`https://greenbone.home.ilpaa.xyz`, login `admin`; details formulas/greenbone README, "Authenticated scans"):

1. First check the stack: `/homelab-status`, GSA login, feed loaded (`podman logs gvmd`: SCAP/CERT
   import finished; ospd-openvas "Finished loading VTs"). Admin password changed + gvmd restarted?
2. Credential `gvm-scan` (Username + SSH Key; private key from `bao kv get -field=private_key -mount=homelab greenbone/scan`).
3. Target A "linux-minions": .23–.31 + cloud-edge 10.99.0.1, port 22, credential `gvm-scan`.
   Target B "infra": FRITZ!Box, Proxmox, TrueNAS (.10), OpenBao (.20), no credential.
4. Task per target, *Full and fast*, no schedule at first (a /24 takes an hour or more; watch
   `podman stats`). B: use *Base*/*Discovery* if a device misbehaves.
5. First report A: package checks present = login works; else read the host's *SSH Login* result.
6. Triage: overrides for false positives, then a weekly schedule outside 02:00–06:00 Berlin.
   ntfy `alerts-scan` announces finished reports.
7. Decide after the first report whether authenticated scans are worth keeping (overlap with
   unattended-upgrades/PatchMon; container images are Trivy's job). If not: delete the OpenBao key
   `greenbone/scan` and remove the `gvm-scan` accounts by hand.

## Syncthing — before first apply (built 2026-12-15)

`formulas/syncthing` on docs is in the tree; not applied until: Tofu `firewall.tf` (docs:
8384 for edge + monitoring, 22000 tcp+udp for the LAN) and the RAM change (docs 3 GB, greenbone
9 GB) are applied. Runs as 33:33 on the existing `documents/nextcloud` export (second mount
`/mnt/syncthing`, folder `vault/`) — no new NAS dataset. Then pairing laptop/phones and the
`vault` folder: formulas/syncthing README. Nextcloud stays on until the vault has synced cleanly
for a week or two; then comment it out (not delete) — keep the dataset.

## Smaller items

- **Old images filled forgejo's disk** (2026-11-26, 100 %; netbox/patchmon postgres PANICked
  and recovered). Fixed the same day: `podman-prune.timer` on every container host (weekly,
  keeps every image a Quadlet unit or container uses — formulas/podman), the runner's
  `forgejo-runner-dind-prune.timer` (daily), and `DiskFillingUp` (root fills within 24h at the
  6h trend). Watch forgejo's disk after busy CI days anyway (7.6 GB free on 2026-11-26).
  **Again 100 % on 2026-12-13** (netbox-postgres PANICked at 12:07, recovered by itself; a git
  push failed with `unpacker error`): stopped CI job containers in dind held 6 GB — the daily
  prune's `--filter until=24h` keeps them on a busy day — plus old images from a day of bumps
  and the retired Renovate 44 image (2 GB). Filled within minutes of the image pulls — too
  fast for the 6h-trend `DiskFillingUp` to be of use.
  Freed by hand: `podman-prune.service`, `docker container prune -f` and `image rm` in dind
  → 13 GB free. Fix on branch `forgejo-runner/disk-guard`: the dind prune removes stopped job
  containers regardless of age, and `DiskFull` (critical, < 5 % for 2m) catches a jump.
- **Porkbun answers every unknown `*.ilpaa.xyz` name with its parking page** (wildcard record at
  Porkbun). A host without the `formulas/hosts` entries or MagicDNS resolves
  `<name>.home.ilpaa.xyz` there instead of to edge and fails TLS (seen in blackbox before its
  restart). Harmless, but confusing; delete the wildcard/parking record at Porkbun if it isn't
  used.

- **Healthchecks logs `Control server error: [Errno 30] Read-only file system: '/opt/healthchecks/'`**
  at every start (jellyfin, since 2026-11-15). gunicorn's control server wants to put a socket in
  the working dir, which the read-only root forbids. Harmless (workers, sendalerts, sendreports
  run), only noise. Fix: a tmpfs for that path in `formulas/healthchecks` (podman spec) or turn
  the control server off via gunicorn config/env — check which the v5 image supports.

- **TrueNAS reports no disk temperatures** (2026-12-13): pool health and space come over SNMP
  (`snmp-exporter`, formulas/infra-exporters), but `hddTempTable` stays empty — TrueNAS' SNMP
  agent reads it from the Netdata chart `truenas_disk_temp`, which this NAS doesn't produce
  (Graphite never had `disk_temperature` either). `TruenasDiskHot` is therefore inert. Not
  pursued for now.

- **Onboard NIC hangs under load on every node** (Intel I219-LM, `e1000e`: `Detected Hardware
  Unit Hang`, the host keeps running but loses its network). pve03 4× on 2026-11-14 (~10k hang
  messages); pve02 on 2026-11-27 19:34–21:12 (2935 messages, until the cable was replugged) —
  salt-master, monitoring and jellyfin unreachable, so no alert left the house (roadmap
  "Blackbox probe from outside"). VMs on the node drop off the network; NFS mounts block
  processes, which shows as load ~100 in the VMs. Replugging the cable brings it back.
  Mitigation, set by hand on all three nodes (not managed by any repo):
  `post-up /usr/sbin/ethtool -K nic0 tso off gso off gro off` under `iface nic0` in
  `/etc/network/interfaces` — pve03 since 2026-11-14, pve01/pve02 since 2026-11-27 (backup
  `interfaces.bak-<date>`). A reinstalled node needs it again. If hangs continue
  (`journalctl -k | grep "Unit Hang"`), the next steps are a USB/PCIe NIC or
  `pcie_aspm=off`. The minions that hung after it: salt-minion reconnect watchdog.

- **bootstrap.sh still assumes GitHub** for the deploy key (registers it via `gh`). Since
  2026-10-26 the master pulls from Forgejo (`pillar/salt-master.sls` `gitfs_remote`), so on a
  rebuilt master the key goes to Forgejo `homelab/IaC-salt` → Settings → Deploy keys (read-only)
  instead. Forgejo must be up for a master rebuild; GitHub's mirror works as a fallback remote.

- **A salt-master restart triggers a highstate on every minion, arrstack/jellyfin included,
  at any hour** (seen 2026-10-26 12:48, when salt-api was introduced). On reconnect, the
  minions fire `salt/minion/<id>/start`, and the start reactor (`formulas/salt-master`)
  applies each one. This is older than salt-api and happens on every master restart, for
  example from a change to `master.d/*.conf` (manual apply, hourly enforce, or now
  `orch.push`). It is harmless while those hosts have no drift, but it bypasses the 03:00–06:00
  window. Possible fixes: the start reactor only applies if the minion itself just booted (an
  uptime check in an orchestrate step), or it runs the drift check instead of a highstate on
  minions that already have one. The same start reactor fires after a VM reboot: on
  2026-12-13 a `qm reboot` of arrstack at 12:00 applied the pending Radarr 7 bump at once,
  not in the night window.

- **gitfs on the master hangs when Forgejo restarts during a fetch** (2026-12-13, Forgejo
  15.0.13 update via its own self-repair). The master's `FileserverUpdate` process kept a dead
  TCP connection to forgejo:2222 open (no keepalive) and held
  `/var/cache/salt/master/gitfs/work/formulas/_/update.lk` for good. Every later
  `fileserver.update` only logged "Update lock file is present … skipping", so the master
  served the old revision. Silent: a `/deploy` dry run came back clean ("no changes")
  against the stale files, and `orch.push`/the night window would apply the old state. Check: `update.lk` older than a few minutes
  and `sudo ss -tnp | grep :2222` shows an ESTAB from the salt-master process. Fix: close that
  one connection (`sudo ss -K -tn dst 192.168.178.29 dport = :2222 sport = :<port>`) — the
  fetch fails and the process drops the lock itself; fallback `salt-run cache.clear_git_lock
  gitfs type=update`. Lasting fix (open): TCP keepalive / an SSH `ServerAliveInterval` for the
  gitfs remote, or an alert on the age of `update.lk`.

- **A fresh VM from Tofu installs the newest 3008.\*, not the pinned Salt version.** The
  bootstrap pin (`IaC-opentofu` `modules/vm-instance`, `salt-pin-1001` = `3008.*`) only fixes
  the line. If the repo has a newer patch than `pillar/salt-minion-version.sls`, the new minion
  is newer than the master. `salt-minion.version` then fails (`…-newer-salt-common`, so
  `SaltDrift`) until it's downgraded by hand or the target is raised (master first,
  `orch.salt-upgrade`). Fix in the Tofu repo: set the module's pin variable to the exact
  target, or bump with Renovate in both repos.

- **apt-daily rarely refreshes the package lists** (seen 2026-10-26): `update-stamp` / lists on
  salt-master and homepage from 2026-10-18, wazuh and monitoring 2026-10-20; the journal shows
  `apt-daily.service` only right after boots, not the twice-daily runs (`OnCalendar=6,18:00`,
  `RandomizedDelaySec=12h`, `Persistent=true`). So u-u ran today against week-old lists.
  Cause not investigated (frequent reboots resetting the random delay? clock jumps?).
  `AptListsStale` (formulas/unattended-upgrades) will surface it; check
  `systemctl list-timers apt-daily.timer` over a few days before changing anything.

- **qBittorrent's WebUI freezes while it moves a finished torrent to the NAS** (2026-10-20,
  19:37–19:44, two South Park season packs): the move from local `incomplete_dir` to
  `/media/torrents` blocks qBittorrent 4.6's main loop — WebUI/API don't answer (LAN timeout,
  gluetun's PF hook `signal: killed`), log shows a gap and then "System wake-up event detected".
  Comes back by itself when the move is done; roughly minutes per tens of GB at the NAS's
  ~110 MB/s. Inherent to the local-disk-then-move design (arrstack README). Options if it
  bothers: accept it. Still the case on qBittorrent 5.3 (2026-11-15, one 6.7 GB movie): main
  thread in D state, WebUI timed out until the NFS writeback had drained, then back by itself.
  Check: `ps -eo pid,stat,comm | grep qbittorrent` (D) and `grep Writeback: /proc/meminfo`
  on arrstack.
- **Proton NAT-PMP renewals fail intermittently** (`recvfrom: connection refused` to
  `10.2.0.1:5351`, several times an hour on 2026-10-20). gluetun retries and gets the same port
  back within seconds, so qBittorrent keeps its listen port — noise, not an outage.
- arrstack majors: Radarr 6, Prowlarr 2, qBittorrent 5 taken 2026-11-14, Prowlarr 3 (.NET 10)
  2026-11-28, Radarr 7 (.NET 10) 2026-12-13. Each major migrates its config/DB one-way: fresh backup first
  (`systemctl start restic-backup.service`, formulas/backup), read the release notes, then bump.
- Grafana 11.6 → 12.4.3 taken 2026-12-13 as the stepping stone (Angular removed, annotation
  table rewrite). The Renovate PR for 13 stays open until 12 has run cleanly: 13 migrates
  dashboards/folders to unified storage on start (rollback = restore the DB backup).

- **Tofu drift issue stays open: permanent diff on the three `debian13_template` VMs**
  (IaC-opentofu, seen 2026-11-14, already present before the move to `backend "pg"`). Every
  plan shows `ipv4_addresses` / `ipv6_addresses` / `network_interface_names`
  `[] -> (known after apply)`: computed fields of templates that never run. So the nightly
  `drift.yml` never sees an empty plan and its issue never closes. Fix in
  `modules/vm-template` (likely `lifecycle { ignore_changes }` or a provider setting), check with
  `tofu plan` → No changes.
