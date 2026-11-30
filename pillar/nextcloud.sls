{#- formulas/nextcloud on docs (.21). Secrets in OpenBao nextcloud/app
   (formulas/nextcloud README "OpenBao"). User files on the NAS: child
   dataset documents/nextcloud with its own NFS export, only for .21, owned
   by 33:33 (www-data), mode 751. DB, config, apps, valkey local. #}
{%- from 'edge-routes.jinja' import edge, urls %}

# The container binds the share; Quadlet adds RequiresMountsFor= itself.
nfs_mounts:
  - name: nextcloud
    server: 192.168.178.10
    export: /mnt/pool01/documents/nextcloud
    mountpoint: /mnt/nextcloud
    opts:
      - _netdev
      - rw
      - noatime

nextcloud:
  lookup:
    admin_password: {{ salt['sdb.get']('sdb://osvault/homelab/data/nextcloud/app?admin_password') | yaml_encode }}
    db_password: {{ salt['sdb.get']('sdb://osvault/homelab/data/nextcloud/app?db_password') | yaml_encode }}
    url: {{ urls['cloud'] }}
    # The blackbox upstream probe asks for the IP (pillar/prometheus.sls).
    trusted_domains: [localhost, 192.168.178.21]
    trusted_proxies: ['{{ edge.ip }}']
    timezone: Europe/Berlin
    default_phone_region: DE
    nfs_mount: nextcloud
    data_dir: /mnt/nextcloud/data
    # Browser and web uploads; the apps upload in chunks anyway.
    config:
      PHP_MEMORY_LIMIT: 1G
      PHP_UPLOAD_LIMIT: 16G
