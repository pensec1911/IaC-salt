{% from "arrstack/map.jinja" import arrstack with context %}
{% from "podman/macros.jinja" import container with context %}

include:
  - arrstack.gluetun

{#- LinuxServer image in gluetun's network namespace (map.jinja attach,
   lsio_podman). PUID/PGID = media, mapped 1:1 in its user namespace. #}
{%- set spec = {
    'name': arrstack.radarr.container_name,
    'image': arrstack.radarr.image,
    'tag': arrstack.radarr.tag,
    'keep_uids': [arrstack.puid],
    'keep_gids': [arrstack.pgid],
    'env': {'PUID': arrstack.puid, 'PGID': arrstack.pgid, 'TZ': arrstack.timezone},
    'volumes': [
        arrstack.config_base ~ '/radarr:/config:rw',
        arrstack.media_mount ~ ':/media:rw',
    ],
} %}
{%- if arrstack.radarr.auth_method %}
{%-   do spec.env.update({'RADARR__AUTH__METHOD': arrstack.radarr.auth_method}) %}
{%- endif %}
{%- do spec.update(arrstack.attach) %}
{%- do spec.update(arrstack.lsio_podman) %}
{{ container('radarr-container', spec, require=[{'user': 'user-media'}, {'file': 'arrstack-radarr-config-dir'}, {'mount': 'nfs-mount-media'}]) }}
