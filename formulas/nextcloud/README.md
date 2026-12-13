# nextcloud formula

Runs [Nextcloud](https://nextcloud.com) (files, calendar, contacts, notes) as three Podman
containers on a private network: `nextcloud` (official image, apache variant), `nextcloud-postgres`
and `nextcloud-valkey` (file locking, cache, sessions), plus a host timer for background jobs.
Depends on `podman` and — when the files live on the NAS — `nfs-mount`. Runs on `docs` (.26),
reached as `https://cloud.home.<domain>` through edge.

## What it manages

- `nextcloud.config`
  - a check that `admin_password`, `db_password` and `url` are set — fails on blank or
    unresolved `sdb://`,
  - `html_dir` (`/opt/nextcloud/html`: code, `config/config.php`, `custom_apps`, `themes`; owned
    by 33:33 — the container's root is a sub-UID and needs a mapped owner to write there),
    `postgres_dir` and `valkey_dir` (`:U`), `dump_dir` (root, 0700),
  - `data_dir` (user files, `/data` in the container) — on the NFS share created as 33 via
    `setpriv` (the NAS squashes root), mode 0770 (Nextcloud insists),
  - `secrets_dir` (0700 root) with `admin_password` and `db_password` as 0444 files, bound to
    `/run/secrets` and read through the image's `*_FILE` support — only on the first start.
  - the post-installation hook (`hooks_dir`): background jobs → Cron,
    `allow_local_remote_servers` (Authentik is on a LAN address — without it the SSO login
    fails with "Could not reach the OpenID Connect provider"), maintenance window 01:00 UTC, `default_phone_region`, installs `apps` (calendar, contacts, notes, user_oidc).
- `nextcloud.container` — network `nextcloud` and on it `nextcloud-postgres`
  (`postgres:18.x-alpine`), `nextcloud-valkey` (no password, no published port), and `nextcloud`
  on `http_port` (8080 → 80). The entrypoint runs as root inside (a sub-UID on the host), copies
  the code into `html_dir` and runs Apache's workers as www-data (33, mapped 1:1). Capabilities
  for exactly that (map.jinja). First start = install (admin, DB, hook); a newer image = `occ
  upgrade`.
- `nextcloud.cron` — `nextcloud-cron.timer` (every 5 min) → `podman exec --user 33 nextcloud php
  -f /var/www/html/cron.php`.

Reverse proxy: `OVERWRITECLIURL=<url>`, `TRUSTED_PROXIES=<edge>`; https comes from edge's
`X-Forwarded-Proto`. **No `OVERWRITEPROTOCOL`**: it forces https redirects on direct requests too,
and the blackbox upstream probe (plain http on :8080) then fails. The installer copies the
`OVERWRITE*` env into `config.php` — removing the env doesn't remove it there
(`occ config:system:delete overwriteprotocol`, done 2026-11-30). `NEXTCLOUD_TRUSTED_DOMAINS` only
at install; later: `occ config:system:set trusted_domains 2 --value=<host>`.

## Pillar

See `pillar.example.sls`. Real values: `pillar/nextcloud.sls`.

## NAS (manual, once — before the first apply)

TrueNAS: child dataset `pool01/documents/nextcloud`, ACL type POSIX, owner `33:33`, mode **751**;
NFS share on exactly that path, host `192.168.178.26` only, maproot/mapall empty. Then
`nfs-mount` mounts it at `/mnt/nextcloud` and Salt creates `data/` (0770) as 33. Same lessons as
paperless (its README "NAS"): own share for the child dataset, 751 not 770 (Podman `statfs`es
bind sources as squashed root).

## OpenBao (manual, once — before the first apply)

```sh
bao kv put -mount=homelab nextcloud/app \
  admin_password="$(openssl rand -base64 24 | tr -d '\n')" \
  db_password="$(openssl rand -hex 24)"
bao kv put -mount=homelab authentik/oidc-nextcloud \
  client_secret="$(openssl rand -hex 32 | tr -d '\n')"
```

`authentik/oidc-nextcloud` is read by edge (provider `nextcloud`, `pillar/authentik.sls`) —
without it edge's highstate fails, so create both before merging.

- `admin_password`/`db_password` only take effect at install. Afterwards: admin via UI/`occ
  user:resetpassword`; the DB credentials live in `config.php` (the installer creates its own
  `oc_admin` role in postgres).

## First run (manual)

The first apply installs Nextcloud (a minute or two; `journalctl -u nextcloud -f`). Log in as
`admin` (password from OpenBao `nextcloud/app`). `occ` from a real terminal:

```sh
ssh -t -i ~/.ssh/homelab debian@192.168.178.26 sudo podman exec -it --user 33 nextcloud php occ <cmd>
```

1. **SSO** (Authentik provider `nextcloud`, callback `/apps/user_oidc/code`):
   ```sh
   NC_OIDC_SECRET=<authentik/oidc-nextcloud client_secret>   # via env, never as an argument
   podman exec -e NC_OIDC_SECRET --user 33 nextcloud php occ user_oidc:provider Authentik \
     --clientid=nextcloud --clientsecret-env=NC_OIDC_SECRET \
     --discoveryuri=https://auth.home.<domain>/application/o/nextcloud/.well-known/openid-configuration \
     --unique-uid=0 --mapping-uid=preferred_username --mapping-display-name=name --mapping-email=email \
     --check-bearer=0 --send-id-token-hint=1
   ```
   Done 2026-11-30 (provider ID 1).
   Then make the SSO user admin: `occ group:adduser admin <user>`. Keep the local `admin` as a
   fallback.
   SSO-only login page (2026-12-13): `occ config:app:set user_oidc allow_multiple_user_backends
   --value=0` — the login page goes straight to Authentik. App passwords (DAVx5, apps) keep
   working. **Break-glass**: `https://cloud.home.<domain>/login?direct=1` shows the form for the
   local `admin`.
2. **Phone profiles / laptop**: Nextcloud app + DAVx5 (calendar, contacts) per profile, each with
   its own **app password** (Settings → Security → Devices & sessions) — revocable one by one.
   Each profile reaches `cloud.home.<domain>` over the tailnet (own Headscale login, admin device
   in `pillar/headscale.sls` `admin_access`).
3. **Obsidian**: vault in a synced folder (Nextcloud desktop client on the laptop, Nextcloud
   app "sync folder"/FolderSync or Remotely Save via WebDAV `https://cloud.home.<domain>/remote.php/dav/files/<user>/`
   on the phone).
4. Settings → Administration → Overview: check the warnings once.

## Day to day

- `occ status`, `occ maintenance:mode --on|--off`, `occ files:scan --all` (after files were put
  on the share directly), `occ db:add-missing-indices` (after upgrades, when the overview asks).
- Background jobs: `systemctl list-timers nextcloud-cron.timer`, `journalctl -u nextcloud-cron`.

## Backup / restore

`pillar/backup.sls` (docs): `html/config`, `html/custom_apps`, `html/themes` and a `pg_dump -Fc`
before each run (`/opt/nextcloud/dump/nextcloud.pgdump`). The core code is re-copied from the
image. User files are on the NAS dataset — TrueNAS snapshots, not restic. Restore on an emptied
`postgres_dir`:

```sh
sudo -i
set -a; . /etc/restic/env; set +a
restic restore latest --target / --include /opt/nextcloud/html --include /opt/nextcloud/dump
systemctl stop nextcloud
podman exec -i nextcloud-postgres pg_restore -U nextcloud -d nextcloud --clean --if-exists --no-owner \
  < /opt/nextcloud/dump/nextcloud.pgdump
systemctl start nextcloud
podman exec --user 33 nextcloud php occ maintenance:data-fingerprint
```

## Upgrades

Renovate tracks the three tags. **Never skip a major**: the entrypoint refuses e.g. 33 → 35
(one major at a time, each started once so it runs `occ upgrade`). Pin to a full
`<major>.<minor>.<patch>-apache` tag; upstream's `stable` lags `latest` by a major on purpose
(app compatibility — check that user_oidc, calendar, contacts, notes support the new major
before bumping). A postgres **major** bump needs a dump/restore into a fresh `postgres_dir`.

## Not managed

- SSO provider in Nextcloud, users, groups, shares, app passwords — UI/`occ`, in the DB.
- Paperless link (External storage: Paperless' `consume/` as scan inbox) — while
  `features.paperless` is off, nothing to link (roadmap).
- Preview generation tuning, Collabora/Talk, mail (`SMTP_*` via `config`).
