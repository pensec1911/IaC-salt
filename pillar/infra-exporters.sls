{#- Exporters for Proxmox, FRITZ!Box and TrueNAS on monitoring
   (formulas/infra-exporters). pve, fritzbox and truenas_snmp are only
   enabled once their secret resolves from OpenBao — before that nothing
   changes on monitoring. pillar/prometheus.sls uses the same three checks
   for its scrape jobs and rules; keep them in step. #}
{%- set pve_token = salt['sdb.get']('sdb://osvault/homelab/data/proxmox/exporter?token_value') or '' %}
{%- set pve = pve_token is string and pve_token | length > 0 and not pve_token.startswith('sdb://') %}
{%- set fritz_password = salt['sdb.get']('sdb://osvault/homelab/data/fritzbox/exporter?password') or '' %}
{%- set fritzbox = fritz_password is string and fritz_password | length > 0 and not fritz_password.startswith('sdb://') %}
{%- set snmp_auth = salt['sdb.get']('sdb://osvault/homelab/data/truenas/snmp?auth_password') or '' %}
{%- set snmp_priv = salt['sdb.get']('sdb://osvault/homelab/data/truenas/snmp?priv_password') or '' %}
{%- set truenas_snmp = snmp_auth is string and snmp_auth | length > 0 and not snmp_auth.startswith('sdb://')
                   and snmp_priv is string and snmp_priv | length > 0 and not snmp_priv.startswith('sdb://') %}
infra-exporters:
  lookup:
{%- if pve %}
    # PVE user + API token (PVEAuditor, privsep off) — formulas/infra-exporters README.
    pve:
      enabled: True
      user: prometheus@pve
      token_name: exporter
      token_value: {{ pve_token | yaml_encode }}
{%- endif %}
{%- if fritzbox %}
    # FRITZ!Box user with only "FRITZ!Box settings" — README.
    fritzbox:
      enabled: True
      name: fritzbox
      hostname: 192.168.178.1
      username: prometheus
      password: {{ fritz_password | yaml_encode }}
{%- endif %}
    # TrueNAS pushes Graphite to monitoring:9109 (Reporting → Exporters, README).
    truenas:
      enabled: True
{%- if truenas_snmp %}
    # SNMPv3 user on TrueNAS (System → Services → SNMP) — README.
    truenas_snmp:
      enabled: True
      username: prometheus
      auth_password: {{ snmp_auth | yaml_encode }}
      priv_password: {{ snmp_priv | yaml_encode }}
{%- endif %}
