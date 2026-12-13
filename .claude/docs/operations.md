# Operations

All `salt` commands run on the master (`ssh salt-master`, then `sudo salt …`). Note
`sudo salt '<minion>' …` — a bare `sudo salt-master …` starts a second master daemon.

## Deploy a change

A push to `main` deploys itself about a minute later on homepage, monitoring, forgejo and salt-master
(and on arrstack/jellyfin between 03:00 and 06:00) via `orch.push`: gitfs event → reactor, dry
run first, `formulas/orch` README. Everything else (wazuh, arrstack/jellyfin by day, or
checking first) goes through `/deploy`.

**New minion**: keys are not auto-accepted — after the Tofu provision, accept it on the master
(`salt-key -a <id>` after comparing fingerprints, formulas/salt-master README "Accepting minion
keys"). Then the start reactor applies the highstate, but only with what the master has at
that point. A VM created before its `top.sls` entry is pushed gets nothing, and `orch.push` skips it because its drift check (which decides
self-repair) only arrives with that first highstate. So run the first `/deploy <minion>` by
hand (forgejo, 2026-10-26).

`/deploy <minion>|all` (`.claude/commands/deploy.md`) runs this, summarizes the dry run and
stops for OK before applying. Overall health: `/homelab-status`.

```sh
# after git push
salt-run fileserver.update             # states (else wait ≤60 s for the gitfs poll)
salt-run git_pillar.update             # pillar
salt '<minion>' saltutil.refresh_pillar
salt '<minion>' state.apply test=True  # always dry-run first
salt '<minion>' state.apply
```

- Use a **full** `state.apply` on the minion, not `state.apply <formula>`, for formulas whose
  requisites come from other formulas (`users`, `podman`, `nfs-mount`) — otherwise
  "Referenced state does not exist for requisite".
- Restarting gluetun restarts every attached arrstack container (systemd `BindsTo`, by design).
- Containers are systemd units named like the container: `systemctl status|restart <name>`,
  `journalctl -u <name>`, `podman ps|logs|exec`. Not `podman stop`/`restart` — `Restart=always`
  undoes a stop at once. More in `formulas/podman/README.md` "Day to day".

## Render check (pre-push)

`.githooks/pre-push` runs on every push to `main` that touches `formulas/`, `salt/` or
`pillar/`: it `git archive`s the pushed commit to salt-master and runs
`formulas/salt-master/files/render-check.py` there — `salt-call --local --id=<minion> state.show_highstate` per
minion in `salt/top.sls`, in a throwaway config dir (doesn't touch the running master or its
gitfs cache), ~5 s. sdb is stubbed, so OpenBao isn't involved. Blocks the push on:

- a Jinja/YAML render error in any state or pillar file (output shows Salt's error, no traceback);
- a requisite pointing at a state that doesn't exist for that minion;
- a bare `sdb://` anywhere in a rendered state.

Not covered: `file.managed` templates (rendered only at apply time) and grain-dependent logic
(the master's grains stand in — all VMs are Debian 13, so that's close). Run it by hand:
`git archive HEAD formulas salt pillar | ssh salt-master 'd=$(mktemp -d); tar -x -m -C $d; python3 $d/formulas/salt-master/files/render-check.py $d; rm -rf $d'`.
Master unreachable: `SKIP_RENDER_CHECK=1 git push` (the secret scan is pre-commit, unaffected).

## Secret scan (CI)

`.forgejo/workflows/secret-scan.yml` runs on every push (any branch) and PR: gitleaks
(default rules + `.gitleaks.toml`) over the new commits — each commit, not just the tip — and
`.githooks/check-secrets.py --all` over the tree. It catches what the pre-commit hook can't:
web-editor commits, Renovate, clones without `core.hooksPath`. Run "workflow_dispatch" in the
Actions tab for a full-history scan. The `pull_request` run is a required check on `main`.
IaC-opentofu runs the same workflow with an identical `.gitleaks.toml` (no `check-secrets`
step there) — change the config in both repos.

On a hit: false positive → `secret-scan: allow` on the line (both scanners honour it), or for
a commit already in history its fingerprint (`<commit>:<file>:<rule>:<line>`, printed by
gitleaks) in `.gitleaksignore`. Real secret → rotate it in OpenBao and the service; history is
not rewritten (the GitHub mirror and every clone already have it).

## Reactor

A minion starting (Tofu provision, reboot, `salt-minion` restart) triggers a full
`state.apply` on it via the master's reactor (`formulas/salt-master`). So a reboot means a
highstate a few seconds later; check it with `salt-run jobs.list_jobs search_function=state.apply`.

Reboots after updates are automatic: `orch-reboot.timer` on the master (03:15 Berlin) runs
`salt-run state.orchestrate orch.reboot`, one pending minion at a time, salt-master last
(`formulas/orch`). Preview with `test=True`; output in `journalctl -u orch-reboot.service`.

A change across several minions: `salt-run state.orchestrate orch.rollout`. It runs a `test=True`
highstate on all of them first, then applies one minion at a time (monitoring first, salt-master
last) and stops on the first failure. Narrowing `tgt` (e.g. leaving out arrstack and jellyfin by
day): `formulas/orch` README.

A push: `salt/fileserver/gitfs/update` with `changed: true` → `orch.push` (see "Deploy a
change"). Check it with `salt-run jobs.list_jobs search_function=runner.state.orchestrate`.

Alertmanager → salt-api (`https://192.168.178.28:8000/hook/alertmanager`, bearer token) →
reactor: on `TargetDown` / `ProbeFailed` the named minion runs its drift check right away, so it
repairs if enforce is allowed now. Otherwise it only reports. `formulas/salt-master` "salt-api".
salt-api log: `journalctl -u salt-api`. Alertmanager's side:
`alertmanager_notifications_failed_total{integration="webhook"}` on monitoring.

No container daemon to watch since the Podman migration: each container's unit restarts itself
(`Restart=always`); a unit that hit systemd's start limit shows in `systemctl --failed` and is
reset by the next highstate (or `systemctl reset-failed <name>; systemctl start <name>`).

## Drift check

Every minion dry-runs its highstate hourly (`formulas/salt-minion`) and exposes the result as
`salt_drift_*` metrics; Prometheus alerts `SaltDrift` / `SaltDriftCheckFailing` /
`SaltDriftCheckStale` / `SaltDriftCheckMissing`. On a `SaltDrift` alert: `salt '<minion>' state.apply test=True` shows
what differs — then either apply (git is right) or commit the change (the VM is right).
Force a check now: `salt '<minion>' schedule.run_job drift-check`.
Self-repair (enforce), per `pillar/top.sls`: hourly at any hour on homepage, monitoring,
salt-master, forgejo, gateway, edge, cloud-edge and docs (`salt-minion-enforce`); arrstack and
jellyfin only 03:00–06:00 Berlin (`salt-minion-enforce-window`, `formulas/salt-minion` "Enforce
window"); wazuh never (manual apply). `orch.push` follows the same split: a dry run on all of
them first, then applies one at a time.

## Disk full

Podman hosts clean up after themselves (formulas/podman "Disk guard"): the apply prunes old images at its
end, `podman-disk-guard.timer` does the cleanup every 10 min once `/` is over 80 %, journald is
capped at 1 GB on every host (formulas/journald). Alerts `DiskGuardNotEnough` / `DiskGuardStale` mean the
automatic part isn't enough or stopped; `DiskAlmostFull` / `DiskFull` still fire as before.
First look: `journalctl -u podman-disk-guard -n 50`, then `du -xh --max-depth=2 /var/lib /opt |
sort -h | tail`, `podman system df` against `du /var/lib/containers` (mapped copies, known-issues).

## Inspect / debug

| Goal | Command |
|---|---|
| Render without applying | `salt '<minion>' state.show_sls <formula>` |
| Pillar a minion sees | `salt '<minion>' pillar.items` / `pillar.get <key>` |
| Verbose | append `-l debug` |
| Stale gitfs | `salt-run fileserver.update`, last resort `salt-run cache.clear_all` |

The `/salt-render-debug` skill walks through render/sync failures in order.

- **Pillar output is masked** on this master (`****`). To check a secret resolved without
  printing it, render the state as JSON and check the value's length / that it doesn't start
  with `sdb:` — e.g. `state.show_sls <formula> --out=json | python3 -c …`.
- A minion briefly "Not connected" usually means the VM rebooted — check `uptime` and
  `systemctl --failed` (the NFS mount especially) before anything else.

## Running non-trivial commands on minions

Nested quoting through `ssh` → `salt cmd.run` → `sh` breaks fast (Go templates in
`podman inspect -f`, JSON, `$` expansions). For anything beyond a one-liner, write a script
locally, `scp` it to the master, `salt-cp <minion> /tmp/x.sh /tmp/x.sh`, run it with
`cmd.run 'sh /tmp/x.sh'`, then delete it on both sides.

## Useful runtime facts

- Container data: `/opt/<formula>/…` on the minion (arrstack: `/opt/arrstack/<app>`).
- qBittorrent WebUI user `admin`. Forgotten password: stop container, remove
  `WebUI\Password_PBKDF2` from `/opt/arrstack/qbittorrent/qBittorrent/qBittorrent.conf`, start —
  a temporary password is printed to `podman logs qbittorrent`. "Bypass authentication for
  clients on localhost" must stay on (port-forwarding hook).
- gluetun logs the hook's `wget` success line as `ERROR [port forwarding] … URL:… [1]` — not an
  error. Real check: `podman exec gluetun wget -qO- http://127.0.0.1:8080/api/v2/app/preferences`
  → `listen_port` matches "port forwarded is …".
- Sonarr/Radarr/Prowlarr API keys: `<ApiKey>` in `/opt/arrstack/<app>/config.xml`;
  `GET /api/v3/health` (Prowlarr `v1`) shows their health warnings.
- After an arrstack restart Prowlarr may flag FlareSolverr as unavailable (it came up first);
  clears on its next health check or `POST /api/v1/indexerproxy/testall`.
