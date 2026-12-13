{% from "infra-exporters/map.jinja" import infra_exporters with context %}
{% from "podman/macros.jinja" import container with context %}
{%- set c = infra_exporters.truenas_snmp %}
{%- if c.enabled %}

include:
  - infra-exporters.config

{#- No secret in the file (placeholders, files/snmp.yml.j2), so 0644 —
   the exporter runs as nobody and reads it through the "other" bits like
   the graphite mapping. #}
infra-exporters-snmp-config:
  file.managed:
    - name: {{ infra_exporters.config_dir }}/snmp.yml
    - source: salt://infra-exporters/files/snmp.yml.j2
    - template: jinja
    - user: root
    - group: root
    - mode: '0644'
    - require:
      - file: infra-exporters-config-dir

{%- set spec = {
    'name': c.container_name,
    'image': c.image,
    'tag': c.tag,
    'ports': [c.host_port ~ ':' ~ c.container_port],
    'volumes': [infra_exporters.config_dir ~ '/snmp.yml:/etc/snmp_exporter/snmp.yml:ro'],
    'command': [
        '--config.file=/etc/snmp_exporter/snmp.yml',
        '--config.expand-environment-variables',
        '--web.listen-address=:' ~ c.container_port,
    ],
} %}
{%- do spec.update({'secret_env': {'SNMP_AUTH_PASSWORD': c.auth_password}}) %}{#- secret-scan: allow (variable, not a value) #}
{%- do spec.secret_env.update({'SNMP_PRIV_PASSWORD': c.priv_password}) %}{#- secret-scan: allow (variable, not a value) #}
{%- do spec.update(c.podman) %}
{{ container('infra-exporters-truenas-snmp-container', spec,
             require=[{'test': 'infra-exporters-secrets-valid'},
                      {'file': 'infra-exporters-snmp-config'}],
             watch=[{'file': 'infra-exporters-snmp-config'}]) }}
{%- endif %}
