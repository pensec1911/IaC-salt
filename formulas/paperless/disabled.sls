{% from "paperless/map.jinja" import paperless with context %}
{% from "podman/map.jinja" import podman with context %}

{#- Applied instead of `paperless` while features.paperless is False
   (pillar/features.jinja, salt/top.sls): stops the three containers and
   removes their Quadlet units, so they don't come back at boot. Data stays
   untouched — /opt/paperless, the NAS share, the users account and the
   mount. Turning the feature back on recreates the units from the normal
   states (README "Disabled"). Names from map.jinja defaults: the pillar
   isn't served while off. #}
{%- set names = [paperless.container_name, paperless.valkey_container_name, paperless.postgres_container_name] %}
{%- for name in names %}

paperless-disabled-{{ name }}-stopped:
  service.dead:
    - name: {{ name }}
    # Unit already gone: skip, or test=True reports it as a pending change (SaltDrift).
    - onlyif: systemctl cat {{ name }}

{%-   for ext in ['container', 'env'] %}

paperless-disabled-{{ name }}-{{ ext }}:
  file.absent:
    - name: {{ podman.quadlet_dir }}/{{ name }}.{{ ext }}
    - require:
      - service: paperless-disabled-{{ name }}-stopped
{%-   endfor %}
{%- endfor %}

paperless-disabled-network:
  file.absent:
    - name: {{ podman.quadlet_dir }}/{{ paperless.network }}.network
    - require:
{%- for name in names %}
      - service: paperless-disabled-{{ name }}-stopped
{%- endfor %}

paperless-disabled-daemon-reload:
  cmd.run:
    - name: systemctl daemon-reload
    - onchanges:
      - file: paperless-disabled-network
{%- for name in names %}
      - file: paperless-disabled-{{ name }}-container
{%- endfor %}
