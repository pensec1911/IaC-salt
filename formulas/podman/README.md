# podman formula

The container runtime of every container host: rootful Podman (Debian trixie, 5.4.2) with
[Quadlet](https://docs.podman.io/en/v5.4.2/markdown/podman-systemd.unit.5.html) units. Every
container is a systemd service named like the container (`systemctl status homepage`), logging to
the journal. Formulas don't write Quadlet files themselves: they hand a container spec from their
`map.jinja` to the `container` macro, which renders the unit and manages it.

Replaced `formulas/docker` (2026-11). That formula stays in the repo, but no minion applies it.

## What it manages

- `podman.install` — `podman`, `crun`, `netavark`, `aardvark-dns`, `catatonit`.
- `podman.config` — the `containers` line in `/etc/subuid` and `/etc/subgid` (the range
  `--userns=auto` carves per-container user namespaces from; Podman 5.4.2 looks for that name —
  the `storage` in the shipped `storage.conf` comment is stale), and
  `/etc/containers/containers.conf.d/50-salt.conf` (`log_driver = journald`,
  `firewall_driver = nftables`).
- `podman.migrate` — on a host that still has Docker: stops and disables `docker.socket`,
  `docker.service` and `containerd.service`, then removes Docker's leftover iptables tables (its
  `FORWARD` policy `DROP` blocks all forwarded traffic of netavark's bridge — containers would
  have no egress). No-op without Docker. See "Migration from Docker".
- `podman.prune` — `/usr/local/sbin/podman-prune` + `podman-prune.timer` (weekly), see
  "Day to day".
- `podman.disk_guard` — `/usr/local/sbin/podman-disk-guard` + `podman-disk-guard.timer` (every
  10 min) and `/etc/disk-guard.d/` for other formulas' cleanup hooks, see "Disk guard".
- `macros.jinja` — `container(id, spec, require=[], watch=[])` and `network(id, name)`.

## The container macro

```jinja
{% from "podman/macros.jinja" import container with context %}
{{ container('homepage-container', spec,
             require=[{'file': 'homepage-settings.yaml'}],
             watch=[{'file': 'homepage-settings.yaml'}]) }}
```

States it creates (`<id>` is the first argument; other states refer to the container as
`service: <id>`):

| State | What |
|---|---|
| `<id>-image` | `podman pull`, only if the image isn't there — a tag bump pulls before the restart, a failed pull is a failed state |
| `<id>-env` / `<id>-secret-env` | `/etc/containers/systemd/<name>.env` (0644, diffed) and `.secret.env` (0600, no diff, only with `secret_env`) |
| `<id>-quadlet` | `/etc/containers/systemd/<name>.container` |
| `<id>-daemon-reload` | runs the Quadlet generator when the unit file changed |
| `<id>` | `service.running <name>`, restarted by any change above or in `watch` |

No `enable`: generated units can't be enabled, the unit's `[Install] WantedBy=` starts it at boot.
Environment goes through files on purpose: `Environment=` lands on podman's command line
(`ps`, `/run/systemd/generator/*.service`, world-readable) and systemd would expand `%` and `$`
in it.

### Container spec

Defaults in `map.jinja` (`container`); a formula sets what it needs, plus a `podman` (or
`<name>_podman`) dict in its own `map.jinja` that is merged last, so pillar can override any key
per container.

| Key | Default | Quadlet |
|---|---|---|
| `name`, `image`, `tag` | — | `ContainerName=` (= unit name), `Image=` (always fully qualified — Debian ships no short-name search list) |
| `user` | none | `User=`/`Group=` from `uid:gid` |
| `userns` | `auto` | `UserNS=`; `host` or `container:<name>` used as given |
| `keep_uids`, `keep_gids` | `[]` | with `auto`: `uidmapping=N:N:1` / `gidmapping=N:N:1` — host id N is id N in the container |
| `no_new_privileges` | `True` | `NoNewPrivileges=true` |
| `drop_caps` / `cap_add` | `[ALL]` / `[]` | `DropCapability=` / `AddCapability=` |
| `read_only` | `True` | `ReadOnly=true` + `ReadOnlyTmpfs=true` (tmpfs on `/tmp`, `/run`, `/var/tmp`) |
| `privileged` | `False` | `PodmanArgs=--privileged` |
| `ports`, `volumes`, `tmpfs`, `devices`, `group_add` | `[]` | `PublishPort=`, `Volume=`, `Tmpfs=`, `AddDevice=`, `GroupAdd=` |
| `env` / `secret_env` | `{}` | `EnvironmentFile=` (see above) |
| `command` | `[]` | `Exec=` (quoted, `%`/`$` escaped) |
| `network` | default bridge | `Network=` — `<name>.network` (see `network` macro) or `<container>.container` (its namespace) |
| `hostname` | — | `HostName=` |
| `podman_args` | `[]` | `PodmanArgs=` |
| `unit` | `{}` | extra `[Unit]` lines, `{'After': ['x.service'], …}` |
| `wanted_by` | `[multi-user.target]` | `[Install] WantedBy=` |
| `restart`, `timeout_start_sec`, `stop_timeout` | `always`, `900`, `60` | `Restart=`, `TimeoutStartSec=`, `StopTimeout=` |

`network(id, name)` writes `<name>.network`: a bridge with DNS by container name (aardvark-dns),
the replacement for a private docker network. Containers join with `network: '<name>.network'`;
Quadlet starts `<name>-network.service` before them.

## User namespaces and file ownership

Every container gets its own range from the `containers` subid range: root and every other id
inside is an unprivileged sub-UID on the host. What that means for data on the host:

- **The app runs as a pinned id** (users-formula account, or 65534/472 for the monitoring
  images): `keep_uids`/`keep_gids` map exactly that id 1:1. Files stay owned by it on the host;
  Salt's `file.directory user:` states, NFS (`root_squash`, media 970) and backups don't change.
- **The image's own service user** (postgres 70, valkey 999, netbox 999, alloy's root): a `:U`
  volume hands the directory to whatever the container's mapping is at start (recursive chown on
  every start — fine for small local dirs). Salt then only creates the directory, without
  `user:`/`group:`, or the two would flip ownership on every run. Two containers sharing one `:U`
  directory share one user namespace (`userns: container:<name>`, see netbox's worker).
- **Never `:U` on NFS** (root_squash refuses the chown; it would rewrite the library) **and never
  map host 999** (that's `salt` on every minion).
- **Read-only config from Salt**: root-owned, 0644 (0444 for secret files in a 0700 dir), bound
  `:ro` — readable through the "other" bits.

## Logs

journald log driver: every line is in the host journal with `CONTAINER_NAME=<name>`.
`journalctl -u <name>` or `journalctl CONTAINER_NAME=<name>`. `formulas/alloy` ships it to Loki
as `job="container"`, `container=<name>`.

## Migration from Docker

`salt/top.sls` lists `podman` where `docker` was. The first highstate stops Docker (its containers
stay in `/var/lib/docker`, stopped), clears its firewall leftovers and starts the Quadlet units on
the same ports, binds and data. Per host:

1. Out of self-repair first (`pillar/top.sls`), so a push doesn't start it on its own; then
   `/deploy <minion>`.
2. Afterwards a reboot proves boot order (mounts, networks, `BindsTo`).
3. **Manual, once the host has run on Podman for a while** — not done by Salt, it's the way back:
   `apt purge docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin`,
   `rm -rf /var/lib/docker /var/lib/containerd /etc/docker /etc/apt/sources.list.d/docker.list`.

**Rollback** (before step 3): `systemctl stop <units>`, remove their files from
`/etc/containers/systemd/`, `systemctl daemon-reload`, revert the commit, put `docker` back in
`salt/top.sls`, `systemctl enable --now docker`, then a highstate (docker_container recreates
everything).

## Day to day

- `podman ps`, `podman logs <name>`, `podman exec -it <name> sh` — as with docker.
- Restart: `systemctl restart <name>` (not `podman restart`; a `podman stop` is undone by
  `Restart=always` at once).
- The generated unit: `systemctl cat <name>`; generator errors: `journalctl -b | grep quadlet`,
  or `/usr/libexec/podman/quadlet -dryrun`.
- Old images: `podman-prune.timer` (Sunday ~07:00) removes every image that no Quadlet unit
  names in `Image=` and no container (running or stopped) uses — not a blind
  `podman image prune -a`, which would take the image of a unit stopped for a backup and
  caddy's locally built one. An image a formula starts with `podman run` (recyclarr) goes
  into a file under `/etc/containers/prune-keep.d/` (one ref per line). By hand:
  `systemctl start podman-prune.service`,
  `journalctl -u podman-prune`.
- Prune after a bump: the last state of every apply (`podman-prune-after-apply`, `order: last`)
  runs the same prune when a dry run of it finds something to remove, i.e. right after the units
  restarted onto new images. A converged host reports nothing, so it adds no drift noise
  (`prune.after_apply: False` turns it off). Why it matters: with `UserNS=auto` podman keeps a full
  ID-mapped copy of an image for every user-namespace range a container started in (the
  image's `mapped-layers` in `overlay-images/images.json`) — 16.6 GB of copies for 4 GB of images
  on monitoring (2026-12-13). The copies only go away with the image, so old images must go
  quickly. Copies of an image that is *still running* can't be removed safely.

## Disk guard

On every host that runs `formulas/podman` (not salt-master, gateway, wazuh), `podman-disk-guard.timer` runs `podman-disk-guard` every `disk_guard.interval` (10 min, no master,
Prometheus or reactor involved — it also works on arrstack/jellyfin outside their enforce window
and when the full disk is the monitoring VM). At or over `threshold_percent` (80, `path` `/`) it
cleans up one step at a time and re-measures after each, stopping once it is under again:

1. `apt-get clean` (`apt_clean`)
2. `podman-prune` (images nothing references)
3. every executable in `/etc/disk-guard.d/`, in name order — a formula drops its own cleanup
   there (forgejo-runner: `20-forgejo-runner-dind-prune`)

Only caches and unreferenced images, never data (databases, Prometheus/Loki TSDB, restic cache).
Output in `journalctl -u podman-disk-guard`; by hand `systemctl start podman-disk-guard.service`.
Metrics `disk_guard_*` (textfile `disk_guard.prom`): `disk_guard_triggered`,
`disk_guard_usage_before_percent` / `_after_percent`, `disk_guard_freed_bytes`,
`disk_guard_failed_actions`, `disk_guard_still_over_threshold`, `disk_guard_threshold_percent`,
`disk_guard_last_check_timestamp_seconds`, `disk_guard_last_trigger_timestamp_seconds`.
Alerts: `DiskGuardNotEnough` (still over after the cleanups for 30 min — something else fills the
disk) and `DiskGuardStale` (the guard didn't run for an hour); `DiskFull` etc. stay as before.
To test: set `disk_guard:threshold_percent` low in `podman:lookup` for one host, apply, watch the
journal, set it back.

## Pillar

None required. `pillar.example.sls` lists the overrides under `podman:lookup`.
