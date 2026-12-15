{#- formulas/syncthing on docs (.26): Obsidian vault between laptop and phone
   profiles. Folder data on the NAS (child dataset documents/syncthing, own
   NFS export for .26 only, owned by 976:976, mode 751); config.xml, keys
   and index DB local (backed up). Nothing to look up in OpenBao: peers are trusted by device
   ID, accepted by hand in the GUI behind forward auth. #}
users:
  accounts:
    # Pinned uid/gid — the container runs as it (Podman User=, mapped 1:1);
    # also the owner of the NAS dataset. Must match syncthing:lookup:uid/gid.
    - name: syncthing
      system: true
      shell: /usr/sbin/nologin
      home: /opt/syncthing
      uid: 976
      gid: 976

# The container binds the share; Quadlet adds RequiresMountsFor= itself.
nfs_mounts:
  - name: syncthing
    server: 192.168.178.10
    export: /mnt/pool01/documents/syncthing
    mountpoint: /mnt/syncthing
    opts:
      - _netdev
      - rw
      - noatime

syncthing:
  lookup:
    uid: 976
    gid: 976
    timezone: Europe/Berlin
