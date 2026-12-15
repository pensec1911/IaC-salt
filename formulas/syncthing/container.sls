{% from "syncthing/map.jinja" import syncthing with context %}
{% from "podman/macros.jinja" import container with context %}

include:
  - syncthing.config

{#- uid/gid mapped 1:1 (the NAS dataset owner, map.jinja). Read-only root:
   everything Syncthing writes is under the binds below or the tmpfs /tmp.
   STNODEFAULTFOLDER: no "Default Folder" in ~ — folders are added by hand
   (README). STGUIADDRESS: reachable from edge, not only from localhost. #}
{%- set spec = {
    'name': syncthing.container_name,
    'image': syncthing.image,
    'tag': syncthing.tag,
    'user': syncthing.uid ~ ':' ~ syncthing.gid,
    'keep_uids': [syncthing.uid],
    'keep_gids': [syncthing.gid],
    'ports': [
        syncthing.gui_port ~ ':8384',
        syncthing.sync_port ~ ':22000/tcp',
        syncthing.sync_port ~ ':22000/udp',
    ],
    'volumes': [
        syncthing.config_dir ~ ':/var/syncthing/config:rw',
        syncthing.data_dir ~ ':/data:rw',
    ],
    'env': {
        'TZ': syncthing.timezone,
        'HOME': '/var/syncthing',
        'STGUIADDRESS': '0.0.0.0:8384',
        'STNODEFAULTFOLDER': '1',
        'STNOUPGRADE': '1',
    },
} %}
{%- do spec.update(syncthing.podman) %}
{{ container('syncthing-container', spec,
             require=[{'file': 'syncthing-config-dir'},
                      {'user': 'user-syncthing'},
                      {'mount': 'nfs-mount-' ~ syncthing.nfs_mount}]) }}
