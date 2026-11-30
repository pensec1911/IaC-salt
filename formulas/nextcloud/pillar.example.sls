# Real data for this minion goes in pillar/nextcloud.sls, referenced from
# pillar/top.sls. This file just documents the schema.

# Optional: user files on an NFS share (formulas/nfs-mount), owned by 33:33
# (www-data) on the NAS, mode 751. Name it in nextcloud:lookup:nfs_mount.
nfs_mounts:
  - name: nextcloud
    server: 192.168.178.10
    export: /mnt/pool01/documents/nextcloud
    mountpoint: /mnt/nextcloud
    opts: [_netdev, rw, noatime]

nextcloud:
  lookup:
    # Required — sdb references, never literals (README "OpenBao").
    admin_password: {{ salt['sdb.get']('sdb://osvault/homelab/data/nextcloud/app?admin_password') | yaml_encode }}
    db_password: {{ salt['sdb.get']('sdb://osvault/homelab/data/nextcloud/app?db_password') | yaml_encode }}
    # Required: the external URL (no trailing slash, no path).
    url: https://cloud.home.example
    # Optional — overrides for formulas/nextcloud/map.jinja defaults.
    tag: 34.0.6-apache
    postgres_tag: 18.7-alpine
    valkey_tag: 9.2.1-alpine
    http_port: 8080
    admin_user: admin
    trusted_domains: [localhost, 192.168.178.21]   # install time only
    trusted_proxies: [192.168.178.30]
    timezone: Europe/Berlin
    default_phone_region: DE
    apps: [calendar, contacts, notes, user_oidc]    # post-installation hook
    cron_interval: 5min
    nfs_mount: nextcloud           # nfs_mounts name -> require mount + create as uid
    data_dir: /mnt/nextcloud/data
    # Extra env for the image (PHP_*, APACHE_BODY_LIMIT, SMTP_*…), merged
    # last. No secrets here.
    config:
      PHP_MEMORY_LIMIT: 1G
      PHP_UPLOAD_LIMIT: 16G
