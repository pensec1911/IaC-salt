{#- formulas/syncthing on docs (.26): Obsidian vault between laptop and phone
   profiles. Folder data on the NAS: the dataset documents/nextcloud (its
   export, .26 only, owned by 33:33 = www-data, mode 751), folder vault/
   beside nextcloud's data/; config.xml, keys
   and index DB local (backed up). Nothing to look up in OpenBao: peers are trusted by device
   ID, accepted by hand in the GUI behind forward auth. #}
# Same export as nextcloud's, own mount; the container binds the share; Quadlet adds RequiresMountsFor= itself.
nfs_mounts:
  - name: syncthing
    server: 192.168.178.10
    export: /mnt/pool01/documents/nextcloud
    mountpoint: /mnt/syncthing
    opts:
      - _netdev
      - rw
      - noatime

syncthing:
  lookup:
    uid: 33
    gid: 33
    timezone: Europe/Berlin
