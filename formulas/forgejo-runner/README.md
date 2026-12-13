# forgejo-runner formula

Runs a [Forgejo Runner](https://forgejo.org/docs/latest/admin/actions/)
(`data.forgejo.org/forgejo/runner`) for Forgejo Actions, with its own Docker-in-Docker sidecar
for the job containers. Depends on the `podman` and `users` formulas. The Forgejo side of the
registration is `forgejo:lookup:runners` (formulas/forgejo).

## What it manages

- `forgejo-runner.config` — `data_dir` (0700, pinned `forgejo-runner` account 973:973) with
  `config.yml` (from `files/config.yml.j2`) and `token` (the registration secret, 0600, read via
  `token_url`), and `dind_dir` for dind's `/var/lib/docker`.
- `forgejo-runner.container` — a private Podman network (`network` macro, DNS by container name), the dind container (privileged,
  `dockerd` on plain TCP `dind_port`, reachable only on that network) and the runner container
  (`DOCKER_HOST` = dind), restarted when config or token change.

## Isolation

Jobs run inside dind, not on the VM's container runtime, so a workflow can't reach the host socket
and can't stop or alter the Forgejo container — the deploy source of the whole homelab. Job
containers aren't privileged, get no docker socket (`docker_host: "-"`), no volumes, and a fresh
network per job. dind itself has to be privileged — the one container exempt from
`formulas/podman`'s hardening (`privileged`, host user namespace, root on the host). The runner is registered for the `homelab`
org only, so it never picks up jobs from other owners. Jobs can still reach the LAN like any
host on it.

## Registration

Offline registration with a shared 40-hex secret (OpenBao `forgejo/runner`, key `secret`):
formulas/forgejo runs `forgejo-cli actions register` with it (again only when it changes), and
this formula derives the runner's uuid from its first 16 chars and uses the whole secret as the
token (forgejo.org docs "Offline registration"). Nothing to click. To rotate, change the last 24
chars in OpenBao and apply forgejo. A missing or malformed secret fails the state. Order on a
fresh Forgejo: install wizard → the `homelab` org → apply (registration waits for the wizard and
fails while the org is missing).

## First apply

The first `state.apply test=True` fails on the dind container ("networks are not present":
test mode doesn't create the network), so `orch.push` aborts its rollout. Apply once by hand
(`/deploy forgejo`). From then on the network exists and dry runs are clean (2026-10-26).

## Pillar

See `pillar.example.sls`. Real values live in `pillar/forgejo.sls`.

## Backup

None needed: config and token come from Salt/OpenBao, `dind_dir` is only an image cache, and job
logs are stored by Forgejo (backed up with it).

## Cache cleanup

`forgejo-runner-dind-prune.timer` (every 6h, `prune.sls`) first removes job containers running
longer than 3h — a runner restart (upgrade, config change) leaves its running jobs behind in
dind, where no timeout ever stops them (2 × 2 GB on 2026-11-26) — then every stopped job container
regardless of age (6 GB piled up within 24h on 2026-12-13 and filled the disk), then runs
`docker system prune -af --filter until=24h` (job images, networks). Running jobs younger than 3h are never
touched; keep `max_job_seconds` above every workflow's `timeout-minutes`. By hand:
`systemctl start forgejo-runner-dind-prune.service`, `journalctl -u forgejo-runner-dind-prune`.

The same script is a hook of the host's disk guard (`/etc/disk-guard.d/20-forgejo-runner-dind-prune`,
formulas/podman README "Disk guard"): when `/` is over the guard's threshold it runs right away
instead of waiting for the timer.
