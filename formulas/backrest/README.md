# backrest formula

Runs [Backrest](https://github.com/garethgeorge/backrest)
([ghcr.io/garethgeorge/backrest](https://github.com/garethgeorge/backrest/pkgs/container/backrest)),
a web UI for restic, as a Podman container (Quadlet unit via `formulas/podman`). It **browses
and restores** the nightly restic repos of `formulas/backup` on the NAS. It doesn't back up,
prune or check anything: no plans, and every repo's prune/check schedule is disabled.
`formulas/backup` stays the only thing that writes snapshots.

Runs on docs (`https://backrest.home.ilpaa.xyz`). Login = Authentik's forward auth only:
`auth_disabled: True` in `pillar/backrest.sls` (2026-12-13). Without it, Backrest asks for its
own admin login (hash from OpenBao, below) — the break-glass switch, e.g. before opening the UI
over an SSH tunnel while the firewall is off.

## What it manages

- `backrest.config`:
  - `backrest-config-valid` fails if the admin hash or the repo password is empty or
    unresolved, or `repos` is empty.
  - `/etc/backrest/external.json` (0644, no secrets): Backrest's declarative config
    (`BACKREST_EXTERNAL_CONFIG`, Backrest ≥ 1.15). It holds one user, one repo per `repos`
    entry (`/repos/<minion>`), and no plans; `autoInitialize`/`autoUnlock` are off. Secrets
    are `${file:/run/secrets/…}` references.
  - `/etc/backrest/secrets/{admin-password-hash,repo-password}` (0444 in a 0700 dir, bound one
    by one).
  - `/opt/backrest/{data,config,cache,restore}`, owned by 3000:3000.
- `backrest.container` runs the container as 3000:3000, mapped 1:1, with a read-only root.
  Port 9898. Binds `/mnt/backups` → `/repos` rw (restic writes lock files even to read). The
  unit waits for the share (`RequiresMountsFor=`) and restarts when the external config or a
  secret changes.

In external-config mode the UI can't change repos, plans or users. Change them in pillar and
apply.

## Why uid 3000, and no host account

The backups dataset on the NAS is owned by `restic` 3000:3000, mode 0700, with root mapped to
it (formulas/backup README "NAS side"). Running as 3000 lets the container reach the repos
without root, and any lock files it writes keep the owner of the nightly run's files. The
number comes from the NAS, so there's no users-formula account. Nothing on the host acts as
it, and the local dirs are owned by the number. Not `:U` (never on NFS).

## Which repos

Only repos with the shared password (OpenBao `restic/repo`): the `repos` list in
`pillar/backrest.sls`. cloud-edge and salt-master have their own passwords on purpose:
salt-master's repo holds the master key. They stay out, and a restore there stays on the
minion itself (formulas/backup README "Restore"). The share is still bound whole, which
gives no more access than root on any backup minion already has.

## Restoring

The UI restores into `/restore` in the container = `/opt/backrest/restore` on docs, as
3000:3000. From there, copy to the target minion (`scp`/`rsync`), fix ownership, then stop and
start the app as in formulas/backup README "Restore". Clean `/opt/backrest/restore` up
afterwards: it's on docs' root disk and not backed up. For a whole-VM restore, keep using
`restic restore` on the minion.

Concurrency: browsing takes restic's shared lock. The nightly `forget --prune` at ~02:00
needs an exclusive one and waits up to `retry_lock` (10 min), so don't leave a long restore
running into 02:00. The container is stopped for docs' own backup then anyway (see below).

## OpenBao (manual, one-time)

```sh
# Backrest's own login (only used with auth_disabled False). Keep the plain password in the password manager.
pw="$(openssl rand -base64 24)"
bao kv put -mount=homelab backrest/admin password="$pw" \
  password_hash="$(mkpasswd -m bcrypt "$pw")"   # Debian: package whois
```

Pillar reads only `password_hash`. `restic/repo` already exists (formulas/backup).

## Checking the config

Before or after a change, on docs:

```sh
podman run --rm -v /etc/backrest/external.json:/e.json:ro \
  ghcr.io/garethgeorge/backrest:<tag> /backrest --validate-config --external-config /e.json
```

`${file:}` references aren't readable there, so expect only errors about those. Logs:
`journalctl -u backrest`.

## Backup

`pillar/backup.sls` (docs): `/opt/backrest/data` (oplog SQLite, jwt-secret) and
`/opt/backrest/config` (mutable config.json: repo GUIDs). The container is stopped for the
~minute of the run. Nothing there is precious: a lost oplog only loses the operation history,
and "Index snapshots" in the UI rebuilds the snapshot list.

## Pillar

See `pillar.example.sls`. Image pin: `map.jinja` (Renovate).
