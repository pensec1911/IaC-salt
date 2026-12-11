{% from "backrest/map.jinja" import backrest with context %}
{% from "podman/macros.jinja" import container with context %}

include:
  - backrest.config

{#- uid/gid mapped 1:1 (the NAS repo owner, map.jinja). Read-only root:
   restic is in the image (/bin/restic), everything Backrest writes is under
   the binds below or the tmpfs /tmp. The share is bound whole and rw —
   restic writes lock files even to read; Quadlet adds RequiresMountsFor=. #}
{%- set spec = {
    'name': backrest.container_name,
    'image': backrest.image,
    'tag': backrest.tag,
    'user': backrest.uid ~ ':' ~ backrest.gid,
    'keep_uids': [backrest.uid],
    'keep_gids': [backrest.gid],
    'ports': [backrest.http_port ~ ':' ~ backrest.container_port],
    'volumes': [
        backrest.data_dir ~ ':/data:rw',
        backrest.config_dir ~ ':/config:rw',
        backrest.cache_dir ~ ':/cache:rw',
        backrest.restore_dir ~ ':/restore:rw',
        backrest.repo_mount ~ ':' ~ backrest.repo_path ~ ':rw',
        backrest.etc_dir ~ '/external.json:/etc/backrest/external.json:ro',
        backrest.secrets_dir ~ '/admin-password-hash:/run/secrets/admin-password-hash:ro',
        backrest.secrets_dir ~ '/repo-password:/run/secrets/repo-password:ro',
    ],
    'env': {
        'TZ': backrest.timezone,
        'BACKREST_PORT': '0.0.0.0:' ~ backrest.container_port,
        'BACKREST_DATA': '/data',
        'BACKREST_CONFIG': '/config/config.json',
        'BACKREST_EXTERNAL_CONFIG': '/etc/backrest/external.json',
        'XDG_CACHE_HOME': '/cache',
        'TMPDIR': '/tmp',
    },
} %}
{%- do spec.update(backrest.podman) %}
{%- set files = [
    {'file': 'backrest-external-config'},
    {'file': 'backrest-secret-admin-password-hash'},
    {'file': 'backrest-secret-repo-password'},
] %}
{{ container('backrest-container', spec,
             require=files + [{'file': 'backrest-data-dir'}, {'file': 'backrest-config-dir'},
                              {'file': 'backrest-cache-dir'}, {'file': 'backrest-restore-dir'},
                              {'mount': 'nfs-mount-' ~ backrest.mount_name}],
             watch=files) }}
