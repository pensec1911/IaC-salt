{#- formulas/backrest on docs (.26): web UI to browse and restore the restic
   repos of formulas/backup on the NAS (/mnt/backups, mounted on docs by
   pillar/backup.sls). Browse/restore only — no plans, prune/check off.

   repos: every repo with the shared password (OpenBao restic/repo) —
   pillar/backup.sls password_path. cloud-edge and salt-master have their
   own passwords on purpose (salt-master's repo holds the master key) and
   stay out. A new backup minion with the shared password goes here too. #}
backrest:
  lookup:
    timezone: Europe/Berlin
    repos:
      - arrstack
      - jellyfin
      - monitoring
      - forgejo
      - gateway
      - edge
      - docs
      - wazuh
    # No own login: Authentik's forward auth is the login (route backrest,
    # auth: forward), decided 2026-12-13. The hash stays as break-glass —
    # auth_disabled False brings the login back.
    auth_disabled: True
    admin_password_hash: {{ salt['sdb.get']('sdb://osvault/homelab/data/backrest/admin?password_hash') | yaml_encode }}
    repo_password: {{ salt['sdb.get']('sdb://osvault/homelab/data/restic/repo?password') | yaml_encode }}
