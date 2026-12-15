# Real data goes in pillar/syncthing.sls, referenced from pillar/top.sls.
#
# Also requires on the same minion: `users` and `nfs-mount` before
# `syncthing` in salt/top.sls, the users:accounts entry and the nfs_mounts
# entry below (pillar/syncthing.sls has both).

users:
  accounts:
    # Pinned: the container runs as it (mapped 1:1), it owns the NAS dataset.
    - name: syncthing
      system: true
      shell: /usr/sbin/nologin
      home: /opt/syncthing
      uid: 976
      gid: 976

nfs_mounts:
  - name: syncthing
    server: 192.168.178.10
    export: /mnt/pool01/documents/syncthing
    mountpoint: /mnt/syncthing
    opts: [_netdev, rw, noatime]

syncthing:
  # Optional — overrides for formulas/syncthing/map.jinja defaults.
  lookup:
    tag: 2.2.0
    timezone: Europe/Berlin
    uid: 976
    gid: 976
