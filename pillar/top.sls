{%- from 'features.jinja' import features %}
base:
  '*':
    - GLOBAL
{%- if features.wazuh %}
    - wazuh-agent
{%- endif %}
    - ntp
    - patchmon-agent
    - salt-minion-version
    - healthchecks-ping

  'homepage,monitoring,salt-master,forgejo,gateway,edge,cloud-edge,docs,greenbone':
    - match: list
    - salt-minion-enforce

  'arrstack,jellyfin':
    - match: list
    - salt-minion-enforce-window

  'arrstack,jellyfin,monitoring,wazuh,forgejo,gateway,edge,cloud-edge,salt-master,docs,greenbone':
    - match: list
    - backup

  # LAN minions: the edge route names in /etc/hosts (formulas/hosts).
  'salt-master,homepage,monitoring,arrstack,wazuh,jellyfin,forgejo,gateway,edge,docs,greenbone':
    - match: list
    - hosts

  'salt-master':
    - salt-master
    - openbao-snapshot

  # salt-master_master: the master's own id, which the orchestrate run
  # (formulas/orch) compiles its pillar for.
  'salt-master,salt-master_master':
    - match: list
    - orch

  'homepage':
    - homepage

  'monitoring':
    - grafana
    - prometheus
    - alertmanager
    # Read by prometheus' blackbox job (probe targets = homepage items).
    - homepage
    - infra-exporters

  'arrstack':
    - nfs-mount
    - arrstack
    - seerr

  'wazuh':
    - wazuh

  'jellyfin':
    - jellyfin
    - ntfy
    - healthchecks

  'forgejo':
    - forgejo
    - netbox
    - patchmon
    - tofu-state

  'cloud-edge':
    - cloud-edge
    - headscale

  'gateway':
    - tailscale

  'edge':
    - caddy
    - authentik

  'docs':
{%- if features.paperless %}
    - paperless
{%- endif %}
    - nextcloud
    # - syncthing   # switched off 2026-12-15, see salt/top.sls
    - backrest

  'greenbone':
    - greenbone
