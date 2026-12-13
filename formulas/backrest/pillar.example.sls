# Real data goes in pillar/backrest.sls, referenced from pillar/top.sls.
#
# Also requires on the same minion: formulas/backup's pillar (the nfs_mounts
# entry `backups` -> /mnt/backups) and `nfs-mount` before `backrest` in
# salt/top.sls. No users-formula account (uid 3000 = the NAS owner).

backrest:
  # Optional except the secrets and repos — overrides for
  # formulas/backrest/map.jinja defaults.
  lookup:
    tag: v1.15.1
    http_port: 9898
    timezone: Europe/Berlin
    instance: homelab          # Backrest instance id, fixed once set
    admin_user: admin
    # True = no own login, the forward auth in front is the login.
    auth_disabled: False
    # Repo directories under /mnt/backups (= minion ids) that share the
    # repo_password below. Repos with their own password stay out.
    repos: [arrstack, jellyfin]
    # Secrets — OpenBao only, never literal (README "OpenBao").
    admin_password_hash: {{ salt['sdb.get']('sdb://osvault/homelab/data/backrest/admin?password_hash') | yaml_encode }}
    repo_password: {{ salt['sdb.get']('sdb://osvault/homelab/data/restic/repo?password') | yaml_encode }}
