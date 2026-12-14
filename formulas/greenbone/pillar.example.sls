# Real data in pillar/greenbone.sls, referenced from pillar/top.sls.
# No users-formula account needed: the containers run with userns host.
greenbone:
  # Optional — defaults and what each key does: formulas/greenbone/map.jinja.
  lookup:
    ntfy_url: "http://192.168.178.24:8090"
    ntfy_topic: alerts-scan
    # Secrets — OpenBao only, never literal (README "OpenBao"); empty = skipped.
    admin_password: {{ (salt['sdb.get']('sdb://osvault/homelab/data/greenbone/admin?password') or '') | yaml_encode }}
    ntfy_token: {{ (salt['sdb.get']('sdb://osvault/homelab/data/ntfy/greenbone?token') or '') | yaml_encode }}
    # Per-container spec overrides by container name (keys: formulas/podman README):
    # podman:
    #   gvmd: {no_new_privileges: true}
