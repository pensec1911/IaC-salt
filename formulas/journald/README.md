# journald formula

Caps the persistent systemd journal (`SystemMaxUse=`, default 1 GB) on every minion. journald's
own default is 10 % of the filesystem — 4 GB on a 40 GB root, which on monitoring was a tenth
of the disk (2026-12-13). Every host ships its journal to Loki (`formulas/alloy`), so the local
copy only has to cover what just happened.

## What it manages

- `/etc/systemd/journald.conf.d/10-homelab.conf` (drop-in; the shipped `journald.conf` stays
  untouched). On a change: `systemctl restart systemd-journald` and `journalctl
  --vacuum-size=<max_use>`, so the new limit takes effect at once.

## Usage

```yaml
# salt/top.sls — every minion
'some-minion':
  - users
  - ntp
  - journald
```

## Pillar

None required. `pillar.example.sls` lists the overrides under `journald:lookup`.

## Checks

- `journalctl --disk-usage` — stays at or under `max_use`.
- `journalctl -u systemd-journald -b | grep -i 'journal.*is currently using'` — the limit journald
  computed at start.
