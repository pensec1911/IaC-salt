{% from "toolbox/map.jinja" import toolbox with context %}
{% from "podman/map.jinja" import podman with context %}

{#- Applied instead of `toolbox` while features.toolbox is False
   (pillar/features.jinja, salt/top.sls): stops both containers and removes
   their Quadlet units, so they don't come back at boot. Stateless — nothing
   else to clean up. Turning the feature back on recreates the units from the
   normal states (README "Disabled"). #}
{%- set names = [toolbox.cyberchef.container_name, toolbox.it_tools.container_name] %}
{%- for name in names %}

toolbox-disabled-{{ name }}-stopped:
  service.dead:
    - name: {{ name }}
    # Unit already gone: skip, or test=True reports it as a pending change (SaltDrift).
    - onlyif: systemctl cat {{ name }}

{%-   for ext in ['container', 'env'] %}

toolbox-disabled-{{ name }}-{{ ext }}:
  file.absent:
    - name: {{ podman.quadlet_dir }}/{{ name }}.{{ ext }}
    - require:
      - service: toolbox-disabled-{{ name }}-stopped
{%-   endfor %}
{%- endfor %}

toolbox-disabled-daemon-reload:
  cmd.run:
    - name: systemctl daemon-reload
    - onchanges:
{%- for name in names %}
      - file: toolbox-disabled-{{ name }}-container
{%- endfor %}
