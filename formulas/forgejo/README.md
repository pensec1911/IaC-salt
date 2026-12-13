# forgejo formula

Runs [Forgejo](https://forgejo.org) (`data.forgejo.org/forgejo/forgejo`, rootless image, LTS
line) as a Podman container (Quadlet unit via `formulas/podman`) with SQLite. Depends on the `podman` and `users` formulas — this
formula only handles the container and its local dirs.

## What it manages

- `forgejo.config` — `data_dir` (default `/opt/forgejo/data`: repos, SQLite DB, attachments
  and `custom/conf/app.ini`), owned by the pinned `git` account (972:972).
- `forgejo.container` — the container, run as that account (`User=`, mapped 1:1 into its user namespace), publishing the web
  UI on `http_port` (3000) and git-over-SSH on `ssh_port` (2222; Forgejo's built-in SSH server,
  so the host's port 22 stays with sshd).
- `extra_ca_certs` — self-signed certs (salt-api) written to `ca_dir` and added via
  `SSL_CERT_DIR` next to the image's CA bundle, so webhooks to salt-api verify TLS without a
  global `SKIP_TLS_VERIFY`.
- `forgejo.runners` — offline registration of Forgejo runners from `forgejo:lookup:runners`
  (`forgejo-cli actions register`, scope + 40-hex secret from OpenBao). It runs again only when
  the secret changes (a sha256 marker in `data_dir`), and not before the install wizard has run.
  The scope (org) must exist first, or the state fails. The runner itself: formulas/forgejo-runner.
- `app.ini` settings from `forgejo:lookup:app_ini`, passed as `FORGEJO__<section>__<KEY>` env
  vars. The image writes them into `app.ini` on every start, so pillar wins over edits in the UI
  or the file for those keys; everything else in `app.ini` stays as Forgejo wrote it.

## Usage

```yaml
# salt/top.sls
'forgejo':
  - users
  - podman
  - forgejo
```

## Pillar

See `pillar.example.sls`. Real values live in `pillar/forgejo.sls`. Nothing in pillar is
secret.

## First run (manual, once)

Open `http://<host>:3000`. The install wizard is pre-filled from the env (SQLite, domain, ports)
— keep those values. Create the admin account there and store its password in OpenBao
(`homelab/forgejo/admin`, keys `username`/`password`). The wizard generates
`SECRET_KEY`/`INTERNAL_TOKEN`/JWT secrets into `data_dir/custom/conf/app.ini` and sets `INSTALL_LOCK`;
they are never in pillar or git, and come back with a restore of `data_dir` (backup).

Losing `app.ini` without a backup means: 2FA secrets and encrypted settings (push-mirror
credentials) are unreadable — restore it, don't re-run the wizard against the old DB.

## Not managed

- Users, orgs, repos, mirrors, deploy keys, webhooks — UI/API, persisted in the DB.
- TLS — plain HTTP in the LAN like the other UIs.
- Git over SSH on 2222 only starts once the wizard has run (install mode serves just the
  wizard page).

## SSO (OAuth sources)

`forgejo:lookup:oauth_sources` (oauth.sls) creates login sources once via
`forgejo admin auth add-oauth`; an existing source of that name is never touched (change it in
Site Administration → Authentication Sources). Creating one fetches the discovery URL, so the
provider has to exist first (Authentik's blueprint) — the first run may fail, the next succeeds.
`pillar/forgejo.sls` adds `authentik`: on the first login Forgejo offers to link the Authentik
identity to an existing local account (sign in with its password once). Registration stays off.

### Login

Browser login is SSO only: `app_ini.service.ENABLE_INTERNAL_SIGNIN: 'false'` hides the
password form (2026-12-13). Git over SSH, the runner and Renovate use keys/tokens and are not
affected; HTTP basic auth on the API/git-over-https stays on (tokens need it).

**Break-glass** (Authentik down): set it to `'true'` in `pillar/forgejo.sls` and apply forgejo,
or use the CLI on the host (`podman exec forgejo forgejo admin user ...`). Linking a *new* local
account to Authentik also needs the form for its one password login.
