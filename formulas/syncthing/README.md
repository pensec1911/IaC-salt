# syncthing formula

> **Switched off since 2026-12-15** — Nextcloud stays the only sync service on docs for now; if
> Nextcloud runs badly on its 3 GB, Syncthing comes back instead. See "Disabled" below.

Runs [Syncthing](https://syncthing.net) (`docker.io/syncthing/syncthing`) as a Podman container
(Quadlet unit via `formulas/podman`) on docs (`https://sync.home.ilpaa.xyz`, forward auth). It is
the always-on peer for the Obsidian vault: laptop and every phone profile sync a folder with it.
Peer-to-peer — a device is trusted by its device ID, accepted by hand in the GUI.

## What it manages

- `syncthing.config`: `/opt/syncthing/{,config}` (config.xml, keys = the device ID, index DB;
  owned by 33:33, 0700; in `pillar/backup.sls`).
- `syncthing.container`: container as 33:33 (www-data, mapped 1:1, read-only root). Ports 8384 (GUI),
  22000 tcp+udp (peers). Binds the NFS share `/mnt/syncthing` → `/data` (folder data) and the
  config dir. Waits for the mount (`RequiresMountsFor=`).
- `syncthing.settings`: through `syncthing cli` (wrapper `/opt/syncthing/cli`, reads the API key from config.xml) in the running container: global discovery, relays,
  NAT traversal, browser start and usage reporting **off**; GUI host check off (edge passes its
  own Host). `config.xml` itself stays Syncthing's — Salt never replaces it.

Local (LAN) discovery stays on. Peers outside the LAN (phone on the tailnet) dial
`tcp://192.168.178.26:22000`: set it as the address of the docs device on that peer.

## Manual steps (not Salt)

1. **TrueNAS**: nothing new — the formula mounts the existing export of `documents/nextcloud`
   (.26 only, owner 33:33, mode 751) a second time at `/mnt/syncthing`; the vault lives in
   `vault/` beside Nextcloud's `data/` and is covered by the same TrueNAS snapshots. The
   dataset must stay when Nextcloud is switched off.
2. **Tofu** (IaC-opentofu `firewall.tf`, docs): 8384/tcp from edge + monitoring, 22000 tcp+udp
   from the LAN. Tailnet: `admin_access` in `pillar/headscale.sls` has 22000 for .26.
3. **Pair devices**: GUI → *Add Remote Device* with the laptop's ID and each phone profile's ID
   (Syncthing-Fork on Android; every profile is its own device). Accept docs on the peer.
4. **Folder `vault`**: GUI → *Add Folder*, path `/data/vault`, type *Send & Receive*, share with
   the devices. *File Versioning* → Staggered (the safety net against a bad sync). Ignore
   patterns on every peer: `.obsidian/workspace*.json`, `.obsidian/cache`.
5. Conflicts show as `*.sync-conflict-*` files next to the original — merge by hand.

## Backup

`/opt/syncthing/config` is in `pillar/backup.sls` (device ID and keys; folder data is on the NAS,
TrueNAS snapshots). Syncthing 2.x keeps its index DB there as SQLite, so `syncthing` is in the
docs `stop_containers` — stopped for the nightly run, never copied while open. Nothing is lost
if the index DB goes: it is rebuilt from the folders.

## Updating

Bump `tag` in `map.jinja` (Renovate does it). Check the release notes for config migrations —
v2 changed the index DB to SQLite.

## Disabled

`salt/top.sls` lists `syncthing.disabled` instead of `syncthing` on docs, `pillar/top.sls` has
`syncthing` commented out. `syncthing.disabled` stops the container and removes its Quadlet
units; `/opt/syncthing` (device ID, keys) and the NFS share content stay. The route `sync`,
the homepage item, the backup path/`stop_containers` entry and the Headscale port 22000 are
commented out in their pillars, the three Syncthing rules in IaC-opentofu `firewall.tf` too.

Back on: swap the two lines in `salt/top.sls` and `pillar/top.sls`, uncomment the route,
homepage item, backup entries, Headscale port and the firewall rules, then apply tofu first,
then `/deploy docs` + edge + homepage.
