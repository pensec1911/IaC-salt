# arrstack formula

Runs qBittorrent, Sonarr, Radarr, Prowlarr, Bazarr, FlareSolverr and slskd (Soulseek) as Podman containers (Quadlet units via `formulas/podman`), all routed
through a VPN (currently Proton VPN) via [gluetun](https://github.com/qdm12/gluetun). Depends on the `podman`,
`users`, and `nfs-mount` formulas — this formula only handles the eight containers and their config.

Unlike `formulas/grafana`/`formulas/prometheus`, this is one formula for a tightly-coupled group
of services (they share gluetun's network namespace) rather than one formula per service.

## Networking model

`gluetun-container` is the only container with its own network stack — everything else attaches
to it via `network_mode: container:gluetun`, so their traffic can only leave through the VPN
tunnel. This has a consequence worth understanding before touching `gluetun.sls`:

**A container sharing another's network namespace can't publish its own ports.** So every WebUI
port (qBittorrent, Sonarr, Radarr, Prowlarr, Bazarr, slskd) is published on `gluetun-container`, not on
the app container it actually belongs to — `port_bindings` in `gluetun.sls` lists all six.

**gluetun's own firewall drops inbound connections by default, even to ports Podman published**,
unless explicitly allowed via `FIREWALL_INPUT_PORTS`. That's the actual mechanism behind "WebUIs
reachable on the LAN, everything else only via the VPN" — it's not a separate exception you have
to build, it's what this one env var (built from the same port values as `port_bindings`, so they
can't drift apart) already does. Nothing else is exposed on the LAN side. On the VPN side,
qBittorrent's torrent port is reachable only with `gluetun:port_forwarding` on (below); slskd's
Soulseek listen port is never forwarded.

### Leak guard (VPN drop)

gluetun's kill switch (`OUTPUT` policy DROP, only `tun0` + the WireGuard endpoint allowed) stops
*new* connections when the tunnel is gone, but its `ESTABLISHED,RELATED` accept isn't tied to an
interface. Taking `tun0` down (2026-10-18) showed packets of already-open connections — FINs and
retransmits to peers/trackers, gluetun's DNS-over-TLS — falling back to `eth0` with the tunnel
address `10.2.0.2` as source and leaving the VM's NIC unmasqueraded. `gluetun.sls` therefore
writes `/iptables/post-rules.txt` (bound from `<config_base>/gluetun/iptables`), which gluetun
runs after its own firewall setup: one `DROP` per address in `wireguard_addresses` for traffic
out of `uplink_interface`. WireGuard only (OpenVPN's tunnel address isn't known up front).

Verify: `podman exec gluetun ip link set tun0 down` while capturing on the VM NIC
(`tcpdump -i eth0 -nn src net 10.0.0.0/8`) — must stay empty; gluetun reconnects by itself
within ~1 min.

### Port forwarding

With `gluetun:port_forwarding: true` (only for providers that support it — Proton yes, Mullvad
no longer), gluetun sets `VPN_PORT_FORWARDING=on` + `PORT_FORWARD_ONLY=on` (so it only picks
servers that support it) and opens the forwarded port in its own firewall itself. The provider
assigns a random port that can change on reconnect, so gluetun calls
`/gluetun/qbittorrent-port-{up,down}.sh` (written by `gluetun.sls`) whenever it does, which set
qBittorrent's listen port and bind it to the VPN interface via the WebUI API. Needs gluetun
≥ v3.41 (`VPN_PORT_FORWARDING_UP_COMMAND` is v3.40, the `{{PORT}}` placeholder v3.41).

**One-time manual step:** the hooks call the API unauthenticated, so in qBittorrent tick
*Tools → Options → WebUI → "Bypass authentication for clients on localhost"*. That only exempts
127.0.0.1 — i.e. the containers sharing gluetun's namespace — not LAN clients, which reach the
WebUI through Podman's port publish. Without it the hook fails with a 403 in the gluetun log and
qBittorrent keeps its old port. Not automated because qBittorrent rewrites its config file on
exit, so a Salt-managed edit races the running container.

**One-time manual step — download paths** (same reason: qBittorrent owns its config). Torrents go
to `/media/torrents/<tv|movies>`, Sonarr/Radarr hardlink from there into `/media/series` /
`/media/movies` (roots of the Jellyfin libraries), so raw release folders never show up in Jellyfin.
Same NFS dataset, so hardlinks work. In qBittorrent: default save path `/media/torrents`, default
Torrent Management Mode **Automatic** (in Manual mode category paths are ignored), category
`tv-sonarr` → `/media/torrents/tv`, `radarr` → `/media/torrents/movies`. Set 2026-10-17 via the
WebUI API (`podman exec qbittorrent curl localhost:8080/api/v2/...`).

**One-time manual step — incomplete torrents on local disk.** Torrents still downloading go to
`/downloads/incomplete` (bound from `qbittorrent:incomplete_dir` on the VM's own disk), and
qBittorrent moves each one to its save path under `/media/torrents` when it completes. Reason:
torrent data arrives as small random writes, and the NAS takes those at only ~1.3 MB/s for all
torrents combined, while the same download to local disk runs at line speed (~10 MB/s) —
measured 2026-10-18; sequential writes like the final move are fast on NFS (~110 MB/s).
In qBittorrent: temp path `/downloads/incomplete`, "Keep incomplete torrents in" **on**
(`temp_path_enabled`), plus OS cache on for disk reads/writes (`disk_io_read_mode` /
`disk_io_write_mode` = 0). Set 2026-10-18 via the WebUI API. The local disk must hold all
active downloads at once (`max_active_downloads`, see below) — size it in IaC-opentofu
(`vms/arrstack`, `disk_size`; 99 GB = 8 × 1080p with room, not 8 Remuxes).

**One-time manual step — queue limits.** qBittorrent's default 3 active downloads let
dead torrents (0 seeds, common for older movies) hold every slot while well-seeded ones sat in
`queuedDL`. Now `max_active_downloads` 8, `max_active_torrents` 15, `max_active_uploads` 8,
`dont_count_slow_torrents` **on** (stalled ones stop counting against the limit). Set
2026-11-01 via the WebUI API.

`prowlarr-container` doesn't get a `media_mount` bind — it only manages indexers and talks to
Sonarr/Radarr over their APIs, it doesn't touch files.

`flaresolverr-container` solves Cloudflare challenges for Prowlarr's indexers. Its port is
deliberately *not* published — only Prowlarr uses it. In Prowlarr: Settings → Indexers → + →
FlareSolverr, host `http://localhost:8191`, give it a tag, and put that tag on the indexers that
need it.

## Recyclarr (TRaSH profiles)

[Recyclarr](https://recyclarr.dev/) syncs the [TRaSH Guides](https://trash-guides.info/)
quality profiles, custom formats (release-group tiers, unwanted formats like BR-DISK/LQ/upscaled,
streaming-service boosts) and quality definitions (file-size limits) into Sonarr and Radarr.
Sonarr/Radarr still pick the releases — Recyclarr only maintains their settings.

- Profiles: Sonarr **WEB-1080p**, Radarr **HD Bluray + WEB**; original language; Golden Rule HD
  (no x265 for HD). Config: `recyclarr:instances` (map.jinja defaults, `pillar.example.sls`),
  rendered to `/opt/arrstack/recyclarr/recyclarr.yml`.
- Run: `recyclarr-sync.timer` daily ~07:00 Berlin (after the 02:00 backup and the 03:00–06:00
  enforce window) → `/usr/local/sbin/recyclarr-sync` → `podman run --rm … recyclarr sync` in gluetun's
  namespace. No permanent container. By hand: `sudo systemctl start recyclarr-sync`.
- Since v9 (.NET 10 native build) it needs an x86-64-v2 CPU (SSE4.2/POPCNT): on `qemu64` the
  container dies at once with "The current CPU is missing one or more of the following
  instruction sets". arrstack has to run with `cpu type host` (IaC-opentofu).
- **API keys**: read from each app's `config.xml` at run time, passed as env vars
  (`!env_var` in recyclarr.yml). Not in OpenBao: the apps generate them, a copy would only drift.
- Metrics `recyclarr_*` (textfile) → `RecyclarrSyncFailed` / `RecyclarrSyncStale`.
- **Don't edit synced profiles/custom formats in the UI** — the next sync overwrites them
  (`reset_unmatched_scores`). Change `recyclarr:instances` instead. Profiles Recyclarr doesn't
  manage (Sonarr's/Radarr's defaults like "Any") are left alone.
- One-time switch after the first sync (2026-10-26, done via API): every series/movie moved to
  the new profile (Sonarr/Radarr mass editor), and Seerr's default profile for Sonarr/Radarr
  (Settings → Services) set to it — Seerr requests otherwise keep using "Any".

## cross-seed (off by default)

Seeds a finished torrent a second time on another **private** tracker, from the same files
(`cross-seed` daemon, `cross-seed.sls`). It lives in gluetun's namespace: qBittorrent
(`127.0.0.1:8080`, the localhost login bypass — no password) and Prowlarr's Torznab feeds
(`/<indexer id>/api`) are on localhost. With `action: inject` a match is injected into qBittorrent as a new torrent
(category `cross-seed-link`) over a **hardlink** in `/media/torrents/cross-seed` — same NFS
dataset, so no extra space; the link dir is created as media (root is squashed). Nothing is
published, no edge route, no homepage tile (daemon API on localhost only).

Default `action: save`: a match only writes the tracker's `.torrent` to
`/opt/arrstack/cross-seed/cross-seeds` (no linking, `strict` matching) — add it to qBittorrent by
hand with the save path of the existing data, then recheck. Once the matches look right: `action: inject` in
`pillar/arrstack.sls` (cross_seed) for the automatic hardlink + add.

Turn on (`features.cross_seed` in `pillar/features.jinja`, then `/deploy arrstack`):

1. Check the trackers' rules: cross-seeding allowed? Only list those in `indexers`
   (`pillar/arrstack.sls`, Prowlarr indexer ids) — never a public tracker.
2. **Manual, once:** Prowlarr's API key into OpenBao `homelab/prowlarr/api`, key `api_key`
   (value: `<ApiKey>` in `/opt/arrstack/prowlarr/config.xml`; `bao kv put`, see
   `.claude/docs/secrets.md`). It is only read while the feature is on.
3. Watch the first run: `journalctl -u cross-seed -f`. It searches new torrents over
   `search_cadence` (default daily) and reads each tracker's RSS (`rss_cadence`); `excludeOlder`
   etc. are cross-seed defaults. Trackers rate-limit — don't shorten the cadences.

Off: container stopped, units removed, `/opt/arrstack/cross-seed` (config, SQLite cache,
logs) kept and backed up (`pillar/backup.sls`). The links stay where they are; torrents already
injected keep seeding in qBittorrent.

## autobrr

Grabs new **freeleech** releases from the trackers' IRC announce channels and hands them to
qBittorrent (`autobrr.sls`, `features.autobrr`). Same namespace as the rest: IRC and the
`.torrent` downloads go through the VPN, qBittorrent is on `127.0.0.1:8080` (localhost login
bypass, no password). WebUI `:7474`, published by gluetun, edge route `autobrr` (forward auth),
homepage tile in Downloads. Salt only runs the container: trackers, IRC keys, filters, the
download client and autobrr's own login live in its SQLite DB / `config.toml` in
`/opt/arrstack/autobrr` — backed up (container stopped for the nightly), no OpenBao entry.
Salt does not touch `config.toml`: autobrr writes its session secret there on first start.

**Manual, once** (UI, `https://autobrr.<domain>`):

1. First visit: create the autobrr user (forward auth is in front, autobrr still asks for
   its own login) — password into the password manager.
2. Settings → Download clients → qBittorrent: host `127.0.0.1`, port `8080`, no user/password,
   TLS off. Enable *Rules*: max active downloads 2–3, so Sonarr/Radarr aren't starved.
3. qBittorrent: category `autobrr`, save path `/media/torrents/autobrr` (Sonarr/Radarr don't
   watch it, Jellyfin never sees it). Seeding limits on it **no lower than each tracker's
   hit-and-run minimum** — freeleech doesn't exempt from H&R.
4. Settings → Indexers → add each tracker (Darkpeers, DigitalCore, DreadVault) with its RSS
   key / passkey, enable IRC and enter the IRC account + key from the tracker's profile
   (DigitalCore also needs the invite command). Trackers' rules: autodownloading allowed?
5. One **filter** for all three indexers: *Freeleech* on, **Max downloads 2 per HOUR**, max
   size ~15–20 GB, category/resolution as wanted, action: qBittorrent, category `autobrr`.
   Max downloads counts per filter — one filter per tracker would triple the rate. 2/h is up to
   48 torrents/day; they have to stay seeding (disk on the NAS, H&R), lower it if it piles up.

Off (`features.autobrr` False): container stopped, unit removed, `/opt/arrstack/autobrr` kept;
gluetun closes 7474 (restarts once). Port 7474 in IaC-opentofu `firewall.tf` stays or goes
with it.

## slskd disabled

> **Off since 2026-12-11** (not used).

`arrstack:lookup:slskd:enabled` (default `True`) switches slskd alone; this repo feeds it from
`features.slskd` (`pillar/features.jinja` → `pillar/arrstack.sls`). Off: `arrstack.slskd` stops
`slskd`, removes its Quadlet `.container`/`.env` and reloads systemd; gluetun no longer opens
5030 (`FIREWALL_INPUT_PORTS` changes, so gluetun and everything attached restarts once); the edge
route, homepage tile and backup `stop_containers` entry go away; the credentials aren't fetched.
**Kept**: `/opt/arrstack/slskd` (still backed up with `/opt/arrstack`), the OpenBao secret
`slskd/credentials`, port 5030 in IaC-opentofu `firewall.tf`. The image goes with the next
`podman-prune.timer` run.

Back on: `'slskd': True` → the normal state recreates the unit with the old config.

## Dedicated user

Unlike grafana/prometheus (which skip a host account because their images bake in a fixed uid),
these images all support flexible ownership, so a real host account is worth having: `pillar/
arrstack.sls` appends a `media` account to `users:accounts` with **pinned** `uid`/`gid` (970/970 by
default) — pinned, not auto-assigned, because `arrstack:lookup:puid`/`pgid` (fed into PUID/PGID
env vars for the LSIO images, and slskd's `user:` override) has to be a number known at Jinja
render time, the same reasoning as grafana/prometheus's pinned uid/gid. If you change one, change
the other to match.

**NAS-side note**: this repo only manages the client side of the mount (see `formulas/nfs-mount`).
Whatever's exporting `pool01/media` needs to actually allow uid/gid 970 to write to it (TrueNAS
maproot/ACL config) — that's outside this repo's reach, check it if writes start failing with
permission errors.

## Login (behind Authentik)

The WebUIs have no login of their own; Authentik's forward auth on edge (routes `auth: forward`)
is the login, and the Proxmox firewall lets only edge + monitoring reach the ports. API keys
(Seerr, Recyclarr, Prowlarr sync, gluetun hooks via localhost) are unaffected. Since 2026-12-13:

- **Sonarr, Radarr, Prowlarr**: `<app>:auth_method: External` in pillar → env
  `<APP>__AUTH__METHOD=External`, which overrides `config.xml`. Remove it = back to the app's
  own login (break-glass, e.g. while a VM firewall is off).
- **Bazarr** (manual, it owns `config.yaml`): Settings → General → Security → Authentication
  **None**.
- **qBittorrent** (manual, it owns its config): Tools → Options → WebUI → "Bypass
  authentication for clients in whitelisted IP subnets" = edge only, `192.168.178.30/32`
  (before: the whole `/24`). Localhost bypass stays (gluetun hooks). Monitoring's probe still
  sees the login page — that's the check that the whitelist is narrow.
- **slskd** (off): when turned back on, `SLSKD_NO_AUTH` would be the equivalent — not wired yet.

## Usage

```yaml
# salt/top.sls
'arrstack':
  - users
  - nfs-mount
  - podman
  - arrstack
```

## Pillar

See `pillar.example.sls` for the full schema. Real values live in `pillar/arrstack.sls`
(referenced from `pillar/top.sls`); the NFS mount itself is `pillar/nfs-mount.sls`.

`gluetun:wireguard_private_key` and (while slskd is enabled) all four `slskd:*` credentials are required in practice (no
sane default — see `map.jinja`) and must be `sdb://` references, never literal values (.claude/docs/secrets.md). `wireguard_addresses` comes from the same WireGuard config the
private key does — not secret on its own, but account-specific, so it's still pillar data you have
to fill in rather than a real default.

## Things worth double-checking before relying on this

- **Image tags** (`gluetun` `v3.41.3`, `slskd` `0.26.1`, the LSIO images) are pinned to specific
  versions per this repo's convention, but picked without being able to check current releases —
  verify they still exist and bump as needed, same as you'd do for any pinned tag here.
- **slskd's env var names** are verified against the running image (`slskd --envars`):
  `SLSKD_USERNAME`/`SLSKD_PASSWORD` (web UI) and `SLSKD_SLSK_USERNAME`/`SLSKD_SLSK_PASSWORD`
  (Soulseek). Unknown `SLSKD_*` vars are ignored silently — a typo means the default web login
  `slskd`/`slskd` and no Soulseek connection, not an error. Re-check after bumping the tag.
