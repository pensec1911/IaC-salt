{% from "arrstack/map.jinja" import arrstack with context %}
{% from "podman/macros.jinja" import container with context %}
{% from "podman/map.jinja" import podman with context %}

{%- if arrstack.autobrr.enabled %}

include:
  - arrstack.gluetun

{#- No config.toml from Salt: autobrr writes it (with its own session
   secret) into /config on first start, next to its SQLite DB — both are in
   the backup. Host/port/log level as env vars, which beat the file; see
   map.jinja. Runs as the pinned media uid:gid (User=), mapped 1:1, like
   cross-seed; /config is all it writes (HOME/XDG point there). No /media
   mount: it only hands releases to qBittorrent's API. #}
{%- set spec = {
    'name': arrstack.autobrr.container_name,
    'image': arrstack.autobrr.image,
    'tag': arrstack.autobrr.tag,
    'user': arrstack.puid ~ ':' ~ arrstack.pgid,
    'keep_uids': [arrstack.puid],
    'keep_gids': [arrstack.pgid],
    'env': {
        'TZ': arrstack.timezone,
        'AUTOBRR__HOST': '0.0.0.0',
        'AUTOBRR__PORT': arrstack.autobrr.port | string,
        'AUTOBRR__LOG_LEVEL': arrstack.autobrr.log_level,
        'AUTOBRR__CHECK_FOR_UPDATES': 'false',
    },
    'volumes': [
        arrstack.config_base ~ '/autobrr:/config:rw',
    ],
} %}
{%- do spec.update(arrstack.attach) %}
{%- do spec.update(arrstack.autobrr.podman) %}
{{ container('autobrr-container', spec,
             require=[{'user': 'user-media'}, {'file': 'arrstack-autobrr-config-dir'}]) }}
{%- else %}

{#- autobrr:enabled False (features.autobrr): stop the container and remove
   its Quadlet units so it doesn't come back with gluetun or at boot.
   /opt/arrstack/autobrr stays (config.sls). #}
arrstack-autobrr-disabled-stopped:
  service.dead:
    - name: {{ arrstack.autobrr.container_name }}
    # Unit already gone: skip, or test=True reports it as a pending change (SaltDrift).
    - onlyif: systemctl cat {{ arrstack.autobrr.container_name }}

{%-   for ext in ['container', 'env'] %}

arrstack-autobrr-disabled-{{ ext }}:
  file.absent:
    - name: {{ podman.quadlet_dir }}/{{ arrstack.autobrr.container_name }}.{{ ext }}
    - require:
      - service: arrstack-autobrr-disabled-stopped
{%-   endfor %}

arrstack-autobrr-disabled-daemon-reload:
  cmd.run:
    - name: systemctl daemon-reload
    - onchanges:
      - file: arrstack-autobrr-disabled-container
{%- endif %}
