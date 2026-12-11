# Established patterns

Each section: the rule, then where to see it implemented. Read the referenced formula before
building something similar.

## Shared `users` formula for service accounts

Service formulas never create users/groups themselves. `formulas/users/init.sls` loops over
`pillar:users:accounts` (list of `{name, uid?, gid?, group?, home?, shell?, system?, sudo?,
password?, ssh_authorized_keys?}`) and emits `group-<name>` + `user-<name>` states. A consuming
formula declares `require: - user: user-<name>`.

- Each service's `pillar/<name>.sls` **appends** its account(s) to `users:accounts`. This only
  merges across pillar files because the master sets `pillar_merge_lists: True`
  (`formulas/salt-master`); without it only the last file's list survives.
- `uid`/`gid` stay unset (auto) unless a consumer needs the number at Jinja render time
  (`PUID`/`PGID`, a container `user`, and with it the 1:1 mapping into the container's user
  namespace — `formulas/podman` README "User namespaces and file ownership"). Then pin it in pillar **and** in the formula's
  `map.jinja`, avoiding 65534/`nobody` and the 1000+ range (the per-minion login account from
  `GLOBAL` lands there).
- Not every container needs a host account: if nothing on the host acts as the image's own
  user, own its dir by the image uid from map.jinja (netbox: 999:0).
- Pinned today: `media` = 970:970 (arrstack + jellyfin, owns the NAS media share), `seerr` =
  971:971 (container `user:` override, image default is uid 1000), `git` 972, `forgejo-runner`
  973, `ntfy` = 974:974 (container `User=`, image default is root), `healthchecks` = 975:975
  (container `User=`, image default is its own `hc`), `paperless` = 979:979 (container `User=`,
  upstream rootless mode; owns the NAS dataset `documents/paperless`), Nextcloud = 33:33 (the
  image's www-data = Debian's www-data on the host, no users-formula account; owns
  `documents/nextcloud`).
- `GLOBAL` creates a sudo login account named after the minion — **unless that name is a
  service's own system user** (packages silently adopt an existing user of their name, turning
  their daemons into a sudo-capable login). Such minions get a renamed login via the map in
  `pillar/GLOBAL.sls` (`wazuh` → `wazuh-admin`). Check this before naming a new VM after its
  service package.
- `users` goes first in the minion's `salt/top.sls` entry.

See `formulas/users/README.md`, `formulas/arrstack` (`media`).

## NFS mounts are Salt state, not Tofu state

"VM X needs share Y at path Z" is pillar data (`nfs_mounts:` list) consumed by
`formulas/nfs-mount` (`mount.mounted`, state ID `nfs-mount-<name>`, fstab-persisted). Consumers
`require: - mount: nfs-mount-<name>`; `nfs-mount` is listed before them in `salt/top.sls`.

- The list lives in whichever pillar file describes the minion (`pillar/nfs-mount.sls` for
  arrstack, inline in `pillar/jellyfin.sls`).
- Consumers that only read get `ro` in the mount opts **and** a `:ro` container bind
  (jellyfin) — arrstack is the only writer on the media share.
- NAS squashes root: create anything on the share as 970 (`setpriv --reuid … install -d`), not
  as root — see `formulas/arrstack/config.sls`.
- Containers that bind a share wait for it on their own: Quadlet adds `RequiresMountsFor=` for
  every bound path, so the unit fails rather than running on the empty mountpoint. If the NAS
  was down at boot, `systemctl start <container>` (or a highstate) once it's back.
  `nfs-mount:lookup:required_by` is only for other units now.
- Never `:U` on a share (root_squash; it would chown the library): the container maps the
  owning uid 1:1 instead (`keep_uids`/`keep_gids`, media 970).

## VPN sidecar (gluetun)

Containers that must share one VPN tunnel join its namespace (`arrstack.attach` in
`formulas/arrstack/map.jinja`: Quadlet `Network=gluetun.container`). Consequences:

- Only the VPN container can publish ports — every WebUI port goes in gluetun's `ports`.
- gluetun's firewall drops inbound even on published ports unless listed in
  `FIREWALL_INPUT_PORTS` (built from the same list as `ports`, so they can't drift).
- Attached units are `BindsTo=gluetun.service` and `WantedBy=gluetun.service`: when gluetun
  goes away (restart, crash) their namespace is gone, so systemd stops them and starts them
  again with gluetun. Each keeps its own user namespace — Podman allows that.
- gluetun's kill switch doesn't cover packets of already-open connections when `tun0` drops —
  `gluetun.sls` adds a post-rule dropping the tunnel address as source on `eth0` (arrstack README
  "Leak guard").
- **Port forwarding** (`gluetun:port_forwarding: true`, provider must support it — Proton yes,
  Mullvad no): gluetun picks only PF servers and calls hook scripts that push the (changing)
  forwarded port into qBittorrent via its API. Needs gluetun ≥ v3.41 and qBittorrent's
  "bypass auth for localhost". Placeholders `{{PORT}}`/`{{VPN_INTERFACE}}` stay inside a Jinja
  string literal in the sls (not rendered there).

See `formulas/arrstack/README.md` ("Networking model", "Port forwarding").

## Security-critical bootstrap stays manual

Where getting something silently wrong is worse than not automating it (TLS cert generation,
an auth-plugin init, credentials Salt can't generate), scope it out of the formula and document
it as a one-time manual step instead of guessing tool invocations. Examples: gitfs deploy key
registration, OpenBao AppRole `secret_id`, Wazuh TLS + indexer security init
(`formulas/wazuh/README.md` "What this formula deliberately does NOT do" is the fullest example),
qBittorrent's localhost-auth toggle.

## Patch, don't replace, a package's shipped config

Native packages ship substantial default config (e.g. Wazuh's `ossec.conf` rules/decoders). When
only some values are pillar-driven, patch them in with `file.blockreplace` (marker-delimited)
instead of a full `file.managed` template that silently drops the rest. Small self-contained
files (`opensearch.yml`) can be fully templated. See `formulas/wazuh`, `formulas/wazuh-agent`.

## Container images

Images are pinned to a specific tag in `map.jinja` (LSIO images: `<version>-ls<build>` or plain
version), always fully qualified (`docker.io/prom/prometheus`, not `prom/prometheus`): Debian's
Podman has no short-name search list, an unqualified name fails to pull. Look up the current tag (Docker Hub / GitHub releases) instead of guessing; bump
deliberately.

Renovate (repo `homelab/renovate`, hourly on the forgejo runner) opens a PR per bump. It finds
the pins with a regex manager in `renovate.json`, which expects the `'image'` line directly
above the `'tag'` line (also prefixed pairs: `'dind_image'`/`'dind_tag'`,
`'postgres_image'`/`'postgres_tag'`, …). Keep that shape in new formulas, or
Renovate won't see them. Odd tag schemes get a `versioning` rule there (LSIO Jellyfin), and
Forgejo is held on its LTS line. Merging is a deploy, so read the PR's release notes first.

CVE scan: `.forgejo/workflows/trivy.yml` (Mondays 04:00 UTC, after every `map.jinja` change on
main, or by hand via workflow_dispatch) runs Trivy over the same image/tag pairs and keeps one
issue "Trivy: HIGH/CRITICAL CVEs in pinned images" in this repo current — only fixable
findings (`--ignore-unfixed`); reopened on findings, closed when clean. The fix is a newer tag
(Renovate PR). Trivy is a sha256-pinned release binary, bumped by hand in the workflow `env`.
Host packages aren't scanned (unattended-upgrades).

## Homepage entries

Every web UI in the homelab is an item in `pillar/homepage.sls` — added in the same change that
brings the UI (new formula, a container added to an existing one, a new Tofu VM or appliance).
Removed when the UI goes away.

- **Group**: the existing one that fits — `Media` (Jellyfin, Seerr), `Arr` (Sonarr, Radarr,
  Prowlarr, Bazarr), `Downloads` (qBittorrent, slskd while `features.slskd`), `Monitoring` (Grafana, Prometheus,
  Alertmanager, Wazuh), `Proxmox` (nodes), `Tools` (CyberChef, IT-Tools — browser toolboxes, while `features.toolbox`), `Infrastructure` (NAS, OpenBao, router, other
  appliances). A new group only if none fits.
- **href**: the app's name, `{{ urls['<name>'] }}` from `pillar/edge-routes.jinja` — so add
  the route first ("Edge routes" below). IP:port only for what isn't routed (FRITZ!Box,
  Wazuh); app ports aren't reachable from browsers any more (Proxmox firewall).
- **icon**: a name from [dashboard-icons](https://github.com/homarr-labs/dashboard-icons) —
  check it exists (`curl -I https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/<name>.png`).
- **description**: a few words on what it's for.
- **Status dot** comes for free (`siteMonitor` = href). Links + dots only — no widgets that need
  credentials.
- **No entry** for things without a human-facing UI: internal helpers (FlareSolverr), exporters
  (node_exporter, cAdvisor), APIs.
- A new VM on a Proxmox node: update that node's `description` in the `Proxmox` group too.
- The host isn't reachable / the port is unknown: ask, don't guess the port.

## Edge routes

Every web UI is reached as `https://<name>.home.ilpaa.xyz` through Caddy on edge. One entry in
`pillar/edge-routes.jinja` (`routes`) drives the Caddyfile, `/etc/hosts` on the LAN minions,
Headscale's DNS records, `urls.<name>` for homepage and the `blackbox-upstream` probe.

- **upstream**: `http://<IP>:<port>` of the app (arrstack apps: the port gluetun publishes);
  `https://…` + `tls_insecure: True` for appliances with self-signed certs; a container name +
  `local: True` for something on edge's own Podman network (not probed from monitoring).
- **auth**: `forward` (Authentik login in front — the default for admin UIs), `oidc` (the app
  logs in against Authentik itself: provider in `pillar/authentik.sls` `oidc_apps` + secret
  `authentik/oidc-<app>`), `none` (own login only: media apps for other users, APIs).
- **Firewall** (other repo!): the app's port must accept edge (.30) and monitoring (.25) in
  IaC-opentofu `firewall.tf` (`fw_rules.<vm>`), else Caddy and the probes hit a DROP. Port
  that other minions call (pings, pushes, agents): from `fw_minions`.
- **Apply**: edge (Caddyfile), cloud-edge (DNS), the LAN minions (`/etc/hosts`; blackbox and
  homepage restart themselves). The app may need its own URL setting (ROOT_URL, allowed hosts,
  CSRF origins — see grafana, forgejo, healthchecks, netbox, patchmon pillars).

## Backup entries

Every service with state Salt can't rebuild (app config, databases, keys/certs) is in
`pillar/backup.sls` — added in the same change that brings the service. Removed when it goes away.

- **paths**: the data dirs (usually under `/opt/<service>`). Not images, not Salt-rendered config,
  not logs/caches/metadata the app re-fetches → `excludes`.
- **stop_containers**: every container with a SQLite DB in those paths (not safe to copy while
  open). Containers sharing a network namespace (gluetun) stop/start fine; the sidecar stays up.
- **New minion**: `backup` in `salt/top.sls` (after `node-exporter` and `nfs-mount`) and the
  minion in the `backup` list match in `pillar/top.sls`. Nothing on the NAS — hosts are `*`.
- **Validation comes for free**: the weekly restore test (formulas/backup README "Restore test")
  restores the latest snapshot and runs `PRAGMA integrity_check` on every SQLite file;
  `RestoreTestFailed`/`RestoreTestStale` alert. After adding paths, run
  `systemctl start restic-backup.service` then `restic-restore-test.service` once.
- **Postgres/MySQL/other server DBs**: a file copy of a running server isn't consistent. Add a
  `dumps` entry (`podman exec` dump into a file under `paths`, pre-run) and exclude the live
  data dir; the restore test checks the dump's header. Example: netbox on forgejo.
- **No entry** for stateless services (exporters, FlareSolverr) or data that's fine to lose
  (Prometheus/Loki TSDB).

## Network topology

Everything Salt manages sits on one flat network (192.168.178.0/24) for now. VLAN-aware design
happens in the OpenTofu/OPNsense repos; so does filtering (Proxmox firewall, IaC-opentofu
`firewall.tf`) — the Headscale ACL is the one access list in this repo, as pillar data. **Don't add VLAN-, subnet- or firewall-aware logic to
formulas or pillar.** If segmentation arrives, expect it as pillar data (an interface/IP override
per minion), not as something formulas special-case.
