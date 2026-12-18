{% from "greenbone/map.jinja" import greenbone with context %}
{% from "podman/macros.jinja" import container, network with context %}
{% from "podman/map.jinja" import podman with context %}

include:
  - greenbone.config

{{ network('greenbone-network', greenbone.network) }}
{%- set net = greenbone.network ~ '.network' %}
{%- set net_req = [{'cmd': 'greenbone-network-daemon-reload'}, {'file': 'greenbone-network'}] %}

{#- Named volumes (podman creates them on first use). Shared by name between
   the containers exactly as in upstream's compose.yaml. #}
{%- set v = {
    'gpg': 'gpg_data_vol', 'scap': 'scap_data_vol', 'cert': 'cert_data_vol',
    'objects': 'data_objects_vol', 'gvmd': 'gvmd_data_vol', 'psql': 'psql_data_vol',
    'vt': 'vt_data_vol', 'notus': 'notus_data_vol', 'psql_sock': 'psql_socket_vol',
    'gvmd_sock': 'gvmd_socket_vol', 'ospd_sock': 'ospd_openvas_socket_vol',
    'redis_sock': 'redis_socket_vol', 'openvas': 'openvas_data_vol',
    'openvas_log': 'openvas_log_data_vol', 'gsa': 'gsa_data_vol',
    'nginx_conf': 'nginx_config_vol', 'nginx_certs': 'nginx_certificates_vol',
} %}

{#- One-shot helper: `podman run --rm` for a step that prepares volumes,
   guarded by a marker named after the image digest — it runs again only
   after an image bump. `pre` runs first (stop what holds the volumes). #}
{%- macro oneshot(id, key, volumes, env={}, command='', pre='', podman_opts='') %}
{%- set img = greenbone.images[key] %}
{%- set ref = img.image ~ ':' ~ img.tag %}
{%- set stamp = (img.tag | replace(':', '-') | replace('@', '-'))[-24:] %}
greenbone-init-{{ id }}:
  cmd.run:
    - name: |
        set -e
        {%- if pre %}
        {{ pre }}
        {%- endif %}
        {{ podman.bin }} run --rm --userns host {{ podman_opts }} \
        {%- for name, value in env | dictsort %}
          -e {{ name }}={{ value }} \
        {%- endfor %}
        {%- for vol in volumes %}
          -v {{ vol }} \
        {%- endfor %}
          {{ ref }} {{ command }}
        touch {{ greenbone.marker_dir }}/{{ id }}-{{ stamp }}
    - creates: {{ greenbone.marker_dir }}/{{ id }}-{{ stamp }}
    - require:
      - cmd: greenbone-image-{{ key }}
      - file: greenbone-marker-dir
{%- endmacro %}


{#- Pull once per image (also the one-shot ones and the tools/feed images). #}
{%- for key, img in greenbone.images | dictsort %}
greenbone-image-{{ key }}:
  cmd.run:
    - name: {{ podman.bin }} pull --quiet {{ img.image }}:{{ img.tag }}
    - unless: {{ podman.bin }} image exists {{ img.image }}:{{ img.tag }}
    - require:
      - sls: podman
{%- endfor %}

{#- The one-shot and tool images run via `podman run --rm`, no Quadlet names
   them, and they are digest-pinned (listed as repo:<none>): without this the
   prune removes them after every apply and the pull states above fetch them
   again — permanent SaltDrift plus a disk/memory churn. #}
greenbone-prune-keep:
  file.managed:
    - name: /etc/containers/prune-keep.d/greenbone
    - contents: |
{%- for key, img in greenbone.images | dictsort %}
        {{ img.image }}:{{ img.tag }}
{%- endfor %}
    - user: root
    - group: root
    - mode: '0644'
    - require:
      - file: podman-prune-keep-dir

{#- Order matters: gpg-data, configure-openvas and gvm-config prepare volumes
   the long-running containers read; the Postgres migrator must see the data
   volume with Postgres stopped (a bump stops gvmd + pg-gvm first). #}
{{ oneshot('pg-gvm-migrator', 'pg-gvm-migrator',
           [v.psql ~ ':/var/lib/postgresql', v.psql_sock ~ ':/var/run/postgresql'],
           pre='systemctl stop gvmd pg-gvm 2>/dev/null || true') }}
{{ oneshot('gpg-data', 'gpg-data', [v.gpg ~ ':/mnt']) }}
{{ oneshot('configure-openvas', 'openvas-scanner',
           [v.openvas ~ ':/mnt', v.openvas_log ~ ':/var/log/openvas',
            greenbone.scripts_dir ~ '/configure-openvas.sh:/configure-openvas.sh:ro'],
           command='/bin/sh /configure-openvas.sh') }}
{{ oneshot('gvm-config', 'gvm-config',
           [v.nginx_conf ~ ':/mnt/nginx/configs', v.nginx_certs ~ ':/mnt/nginx/certs'],
           env={'ENABLE_NGINX_CONFIG': 'true', 'ENABLE_TLS_GENERATION': 'true'}) }}

{#- Podman default capability set, writable root fs, see map.jinja. #}
{%- set base = salt['slsutil.merge'](greenbone.container_defaults, {'network': net}) %}
{#- What differs per container (name = container name = DNS name on the
   network, as in upstream's compose.yaml). Pillar greenbone:lookup:podman:<name>
   overrides any key. #}
{%- set S = {
    'redis-server': {'key': 'redis-server',
        'volumes': [v.redis_sock ~ ':/run/redis/']},
    'pg-gvm': {'key': 'pg-gvm',
        'volumes': [v.psql ~ ':/var/lib/postgresql', v.psql_sock ~ ':/var/run/postgresql']},
    'gvmd': {'key': 'gvmd',
        'volumes': [
            v.gvmd ~ ':/var/lib/gvm',
            v.scap ~ ':/var/lib/gvm/scap-data/',
            v.cert ~ ':/var/lib/gvm/cert-data',
            v.objects ~ ':/var/lib/gvm/data-objects/gvmd',
            v.vt ~ ':/var/lib/openvas/plugins',
            v.psql ~ ':/var/lib/postgresql',
            v.gvmd_sock ~ ':/run/gvmd',
            v.ospd_sock ~ ':/run/ospd',
            v.psql_sock ~ ':/var/run/postgresql'],
        'unit': {'Wants': ['pg-gvm.service'], 'After': ['pg-gvm.service']}},
    'gsa': {'key': 'gsa',
        'env': {'MOUNT_PATH': '/mnt/web', 'KEEP_ALIVE': '1'},
        'volumes': [v.gsa ~ ':/mnt/web']},
    'gsad': {'key': 'gsad',
        'env': {'GSAD_HTTP_ONLY': 'true', 'GSAD_API_ONLY': 'true', 'GSAD_FOREGROUND': 'true'},
        'volumes': [v.gvmd_sock ~ ':/run/gvmd'],
        'unit': {'Wants': ['gvmd.service'], 'After': ['gvmd.service']}},
    'nginx': {'key': 'nginx',
        'ports': [greenbone.https_port ~ ':443'],
        'volumes': [
            v.nginx_conf ~ ':/etc/nginx/conf.d:ro',
            v.nginx_certs ~ ':/etc/nginx/certs:ro',
            v.gsa ~ ':/usr/share/nginx/html:ro'],
        'unit': {'Wants': ['gsa.service', 'gsad.service'], 'After': ['gsa.service', 'gsad.service']}},
    'openvasd': {'key': 'openvas-scanner',
        'env': {'OPENVASD_MODE': 'service_notus', 'GNUPGHOME': '/etc/openvas/gnupg', 'LISTENING': '0.0.0.0:80'},
        'volumes': [
            v.openvas ~ ':/etc/openvas',
            v.openvas_log ~ ':/var/log/openvas',
            v.gpg ~ ':/etc/openvas/gnupg',
            v.notus ~ ':/var/lib/notus']},
    'ospd-openvas': {'key': 'ospd-openvas',
        'hostname': 'ospd-openvas.local',
        'cap_add': greenbone.scanner_caps,
        'podman_args': greenbone.scanner_podman_args,
        'command': ['ospd-openvas', '-f', '--config', '/etc/gvm/ospd-openvas.conf',
                    '--notus-feed-dir', '/var/lib/notus/advisories', '-m', '666'],
        'volumes': [
            v.gpg ~ ':/etc/openvas/gnupg',
            v.vt ~ ':/var/lib/openvas/plugins',
            v.notus ~ ':/var/lib/notus',
            v.ospd_sock ~ ':/run/ospd',
            v.redis_sock ~ ':/run/redis/',
            v.openvas ~ ':/etc/openvas/',
            v.openvas_log ~ ':/var/log/openvas'],
        'unit': {'Wants': ['redis-server.service'], 'After': ['redis-server.service']}},
} %}

{%- macro run(name, require=[]) %}
{%- set e = S[name] %}
{%- set img = greenbone.images[e.key] %}
{%- set s = salt['slsutil.merge'](base, {'name': name, 'image': img.image, 'tag': img.tag}) %}
{%- set s = salt['slsutil.merge'](s, e, strategy='recurse', merge_lists=False) %}
{%- set s = salt['slsutil.merge'](s, greenbone.podman.get(name, {}), strategy='recurse', merge_lists=False) %}
{{ container('greenbone-' ~ name, s, require=net_req + [{'cmd': 'greenbone-image-' ~ e.key}] + require) }}
{%- endmacro %}

{#- Start order is the unit After=/Wants= above plus these requires; the
   rest is Restart=always (gvmd retries until Postgres and the feed are
   there, like upstream's depends_on loops). #}
{{ run('redis-server') }}
{{ run('pg-gvm', [{'cmd': 'greenbone-init-pg-gvm-migrator'}]) }}
{{ run('gvmd', [{'service': 'greenbone-pg-gvm'}]) }}
{{ run('gsa') }}
{{ run('gsad', [{'service': 'greenbone-gvmd'}]) }}
{{ run('nginx', [{'cmd': 'greenbone-init-gvm-config'}, {'service': 'greenbone-gsa'}, {'service': 'greenbone-gsad'}]) }}
{{ run('openvasd', [{'cmd': 'greenbone-init-gpg-data'}, {'cmd': 'greenbone-init-configure-openvas'}]) }}
{{ run('ospd-openvas', [{'cmd': 'greenbone-init-gpg-data'}, {'cmd': 'greenbone-init-configure-openvas'}, {'service': 'greenbone-redis-server'}]) }}
