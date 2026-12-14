users:
  accounts:
    # Pinned uid/gid — the container runs as it (Podman User=, mapped 1:1).
    # Must match ntfy:lookup:uid/gid below.
    - name: ntfy
      system: true
      shell: /usr/sbin/nologin
      home: /var/lib/ntfy
      uid: 974
      gid: 974

{#- Healthchecks (formulas/healthchecks, same VM) publishes missed
   heartbeats with its own user, write-only on alerts-critical — listed
   only once its token is in OpenBao, so ntfy keeps working before that. #}
{%- set hc_token = salt['sdb.get']('sdb://osvault/homelab/data/ntfy/healthchecks?token') or '' %}
{%- set hc_publisher = hc_token is string and hc_token.startswith('tk_') %}
{#- Greenbone (formulas/greenbone, own VM) publishes scan summaries to
   alerts-scan with its own user, write-only on that topic — listed only once
   its token is in OpenBao (ntfy/greenbone: password_hash, token). #}
{%- set gb_token = salt['sdb.get']('sdb://osvault/homelab/data/ntfy/greenbone?token') or '' %}
{%- set gb_publisher = gb_token is string and gb_token.startswith('tk_') %}
# Push notifications for Alertmanager (pillar/alertmanager.sls), LAN only.
# Topics alerts-critical / alerts-warning; the alertmanager user may only
# publish to alerts-*, everyone else is denied. Phone: ntfy app, server
# below, log in as admin (OpenBao ntfy/admin), subscribe to both topics.
ntfy:
  lookup:
    uid: 974
    gid: 974
    base_url: "http://192.168.178.24:8090"
    admin_password_hash: {{ salt['sdb.get']('sdb://osvault/homelab/data/ntfy/admin?password_hash') | yaml_encode }}
    publisher_password_hash: {{ salt['sdb.get']('sdb://osvault/homelab/data/ntfy/alertmanager?password_hash') | yaml_encode }}
    publisher_token: {{ salt['sdb.get']('sdb://osvault/homelab/data/ntfy/alertmanager?token') | yaml_encode }}
    extra_publishers:
{%- if hc_publisher %}
      - user: healthchecks
        password_hash: {{ salt['sdb.get']('sdb://osvault/homelab/data/ntfy/healthchecks?password_hash') | yaml_encode }}
        token: {{ hc_token | yaml_encode }}
        topics:
          - alerts-critical
{%- endif %}
{%- if gb_publisher %}
      - user: greenbone
        password_hash: {{ salt['sdb.get']('sdb://osvault/homelab/data/ntfy/greenbone?password_hash') | yaml_encode }}
        token: {{ gb_token | yaml_encode }}
        topics:
          - alerts-scan
{%- endif %}
{%- if not hc_publisher and not gb_publisher %} []
{%- endif %}
