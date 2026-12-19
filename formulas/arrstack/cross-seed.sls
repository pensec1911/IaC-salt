{% from "arrstack/map.jinja" import arrstack with context %}
{% from "podman/macros.jinja" import container with context %}
{% from "podman/map.jinja" import podman with context %}

{%- if arrstack.cross_seed.enabled %}

include:
  - arrstack.gluetun

{#- Link dir on the NFS dataset (hardlinks need the same filesystem as the
   torrents). Created as puid/pgid, not as root: root is squashed there —
   same reasoning as arrstack-incomplete-dir in config.sls. #}
arrstack-cross-seed-link-dir:
  cmd.run:
    - name: setpriv --reuid={{ arrstack.puid }} --regid={{ arrstack.pgid }} --clear-groups install -d -m 0775 {{ arrstack.cross_seed.link_dir | replace('/media', arrstack.media_mount, 1) }}
    - creates: {{ arrstack.cross_seed.link_dir | replace('/media', arrstack.media_mount, 1) }}
    - require:
      - user: user-media
      - mount: nfs-mount-media

{#- config.js: no secret in it, the Prowlarr key comes in as an env var
   (secret env file) and the Torznab URLs are built from it at start. #}
arrstack-cross-seed-config:
  file.managed:
    - name: {{ arrstack.config_base }}/cross-seed/config.js
    - source: salt://arrstack/files/cross-seed.config.js.j2
    - template: jinja
    - user: {{ arrstack.puid }}
    - group: {{ arrstack.pgid }}
    - mode: '0644'
    - require:
      - file: arrstack-cross-seed-config-dir

{#- Runs as the pinned media uid:gid (User=), mapped 1:1 — hardlinks on the
   NFS share need exactly that owner. The image's own entrypoint wants /config
   writable (database, logs), nothing else. Prowlarr API key = secret env. #}
{%- set spec = {
    'name': arrstack.cross_seed.container_name,
    'image': arrstack.cross_seed.image,
    'tag': arrstack.cross_seed.tag,
    'user': arrstack.puid ~ ':' ~ arrstack.pgid,
    'keep_uids': [arrstack.puid],
    'keep_gids': [arrstack.pgid],
    'command': ['daemon'],
    'env': {'TZ': arrstack.timezone},
    'secret_env': {},
    'volumes': [
        arrstack.config_base ~ '/cross-seed:/config:rw',
        arrstack.media_mount ~ ':/media:rw',
    ],
} %}
{%- do spec.secret_env.update({'PROWLARR_APIKEY': arrstack.cross_seed.prowlarr_api_key}) %}{#- secret-scan: allow (variable, not a value) #}
{%- do spec.update(arrstack.attach) %}
{%- do spec.update(arrstack.cross_seed.podman) %}
{{ container('cross-seed-container', spec,
             require=[{'user': 'user-media'}, {'file': 'arrstack-cross-seed-config-dir'},
                      {'cmd': 'arrstack-cross-seed-link-dir'}, {'mount': 'nfs-mount-media'}],
             watch=[{'file': 'arrstack-cross-seed-config'}]) }}
{%- else %}

{#- cross_seed:enabled False (features.cross_seed): stop the container and
   remove its Quadlet units so it doesn't come back with gluetun or at boot.
   /opt/arrstack/cross-seed stays (config.sls). #}
arrstack-cross-seed-disabled-stopped:
  service.dead:
    - name: {{ arrstack.cross_seed.container_name }}
    # Unit already gone: skip, or test=True reports it as a pending change (SaltDrift).
    - onlyif: systemctl cat {{ arrstack.cross_seed.container_name }}

{%-   for ext in ['container', 'env', 'secret.env'] %}

arrstack-cross-seed-disabled-{{ ext | replace('.', '-') }}:
  file.absent:
    - name: {{ podman.quadlet_dir }}/{{ arrstack.cross_seed.container_name }}.{{ ext }}
    - require:
      - service: arrstack-cross-seed-disabled-stopped
{%-   endfor %}

arrstack-cross-seed-disabled-daemon-reload:
  cmd.run:
    - name: systemctl daemon-reload
    - onchanges:
      - file: arrstack-cross-seed-disabled-container
{%- endif %}
