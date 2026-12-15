# Real data goes in pillar/syncthing.sls, referenced from pillar/top.sls.
#
# Also requires on the same minion: `nfs-mount` before `syncthing` in
# salt/top.sls and the nfs_mounts entry below. No users-formula account:
# 33:33 is the NAS dataset's owner (www-data).

nfs_mounts:
  - name: syncthing
    server: 192.168.178.10
    export: /mnt/pool01/documents/nextcloud
    mountpoint: /mnt/syncthing
    opts: [_netdev, rw, noatime]

syncthing:
  # Optional — overrides for formulas/syncthing/map.jinja defaults.
  lookup:
    tag: 2.2.0
    timezone: Europe/Berlin
    uid: 33
    gid: 33
