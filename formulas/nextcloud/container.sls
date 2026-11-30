{% from "nextcloud/map.jinja" import nextcloud with context %}
{% from "podman/macros.jinja" import container, network with context %}

include:
  - nextcloud.config
{{ network('nextcloud-network', nextcloud.network) }}
{%- set net = nextcloud.network ~ '.network' %}
{%- set net_req = [{'cmd': 'nextcloud-network-daemon-reload'}, {'file': 'nextcloud-network'}] %}

{#- postgres runs as its image user directly, data dir handed to it by :U.
   postgres >= 18 keeps PGDATA in a versioned subdir below the mount. #}
{%- set postgres = {
    'name': nextcloud.postgres_container_name,
    'image': nextcloud.postgres_image,
    'tag': nextcloud.postgres_tag,
    'user': nextcloud.postgres_user,
    'network': net,
    'env': {
        'POSTGRES_DB': nextcloud.db_name,
        'POSTGRES_USER': nextcloud.db_user,
        'POSTGRES_PASSWORD_FILE': '/run/secrets/db_password',
        'TZ': nextcloud.timezone,
    },
    'volumes': [
        nextcloud.postgres_dir ~ ':/var/lib/postgresql:U',
        nextcloud.secrets_dir ~ '/db_password:/run/secrets/db_password:ro',
    ],
} %}
{%- do postgres.update(nextcloud.postgres_podman) %}
{{ container('nextcloud-postgres-container', postgres,
             require=net_req + [{'file': 'nextcloud-postgres-dir'}, {'file': 'nextcloud-secret-db_password'}]) }}

{#- File locking, distributed cache and PHP sessions (the image's
   redis.config.php and session ini read REDIS_HOST). No persistence
   needed — locks and cache are rebuilt. #}
{%- set valkey = {
    'name': nextcloud.valkey_container_name,
    'image': nextcloud.valkey_image,
    'tag': nextcloud.valkey_tag,
    'user': nextcloud.valkey_user,
    'network': net,
    'volumes': [nextcloud.valkey_dir ~ ':/data:U'],
} %}
{%- do valkey.update(nextcloud.valkey_podman) %}
{{ container('nextcloud-valkey-container', valkey,
             require=net_req + [{'file': 'nextcloud-valkey-dir'}]) }}

{#- The entrypoint installs Nextcloud on the first start (admin + DB from
   the *_FILE secrets, then the post-installation hook) and runs
   `occ upgrade` when the image is newer than the installed version — one
   major at a time (README "Upgrades"). OVERWRITECLIURL/TRUSTED_PROXIES go
   through the image's reverse-proxy.config.php. No OVERWRITEPROTOCOL: it
   would force https redirects on direct :80 requests too (the upstream
   probe then speaks TLS to plain http) — https comes from edge's
   X-Forwarded-Proto, believed because edge is a trusted proxy. #}
{%- set url_host = nextcloud.url.split('://')[-1].split('/')[0].split(':')[0] %}
{%- set env = {
    'NEXTCLOUD_ADMIN_USER': nextcloud.admin_user,
    'NEXTCLOUD_ADMIN_PASSWORD_FILE': '/run/secrets/admin_password',
    'NEXTCLOUD_DATA_DIR': '/data',
    'NEXTCLOUD_TRUSTED_DOMAINS': ([url_host] + nextcloud.trusted_domains) | unique | join(' '),
    'POSTGRES_HOST': nextcloud.postgres_container_name,
    'POSTGRES_DB': nextcloud.db_name,
    'POSTGRES_USER': nextcloud.db_user,
    'POSTGRES_PASSWORD_FILE': '/run/secrets/db_password',
    'REDIS_HOST': nextcloud.valkey_container_name,
    'OVERWRITECLIURL': nextcloud.url,
    'TZ': nextcloud.timezone,
} %}
{%- if nextcloud.trusted_proxies %}
{%-   do env.update({'TRUSTED_PROXIES': nextcloud.trusted_proxies | join(' ')}) %}
{%- endif %}
{%- do env.update(nextcloud.config) %}
{%- set volumes = [
    nextcloud.html_dir ~ ':/var/www/html',
    nextcloud.data_dir ~ ':/data',
    nextcloud.hooks_dir ~ '/post-installation:/docker-entrypoint-hooks.d/post-installation:ro',
    nextcloud.secrets_dir ~ '/admin_password:/run/secrets/admin_password:ro',
    nextcloud.secrets_dir ~ '/db_password:/run/secrets/db_password:ro',
] %}
{%- set backends = [nextcloud.postgres_container_name ~ '.service', nextcloud.valkey_container_name ~ '.service'] %}
{%- set web = {
    'name': nextcloud.container_name,
    'image': nextcloud.image,
    'tag': nextcloud.tag,
    'keep_uids': [nextcloud.uid],
    'keep_gids': [nextcloud.gid],
    'network': net,
    'ports': [nextcloud.http_port ~ ':80'],
    'env': env,
    'volumes': volumes,
    'unit': {'Wants': backends, 'After': backends},
} %}
{%- do web.update(nextcloud.podman) %}
{{ container('nextcloud-container', web,
             require=[{'file': 'nextcloud-html-dir'},
                      {('cmd' if nextcloud.nfs_mount else 'file'): 'nextcloud-data-dir'},
                      {'file': 'nextcloud-hook-post-installation'},
                      {'service': 'nextcloud-postgres-container'},
                      {'service': 'nextcloud-valkey-container'}],
             watch=[{'file': 'nextcloud-secret-admin_password'},
                    {'file': 'nextcloud-secret-db_password'}]) }}
