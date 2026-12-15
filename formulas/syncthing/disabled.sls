{% from "syncthing/map.jinja" import syncthing with context %}
{% from "podman/map.jinja" import podman with context %}

{#- Applied instead of `syncthing` while it is switched off (salt/top.sls,
   2026-12-15: Nextcloud stays the only sync service on docs for now):
   stops the container and removes its Quadlet units, so it doesn't come
   back at boot. Data stays untouched — /opt/syncthing (device ID, keys) and
   the NFS share. Switching it on again = list `syncthing` instead of
   `syncthing.disabled` in salt/top.sls and pillar/top.sls (README
   "Disabled"). Names from map.jinja defaults: the pillar isn't served
   while off. #}
{%- set name = syncthing.container_name %}

syncthing-disabled-stopped:
  service.dead:
    - name: {{ name }}
    # Unit already gone: skip, or test=True reports it as a pending change (SaltDrift).
    - onlyif: systemctl cat {{ name }}

{%- for ext in ['container', 'env'] %}

syncthing-disabled-{{ ext }}:
  file.absent:
    - name: {{ podman.quadlet_dir }}/{{ name }}.{{ ext }}
    - require:
      - service: syncthing-disabled-stopped
{%- endfor %}

syncthing-disabled-daemon-reload:
  cmd.run:
    - name: systemctl daemon-reload
    - onchanges:
      - file: syncthing-disabled-container
