{#- pillar/features.jinja switches, exported by pillar/GLOBAL.sls. #}
{%- set wazuh = salt['pillar.get']('features:wazuh', False) %}
{%- set paperless = salt['pillar.get']('features:paperless', False) %}
{%- set toolbox = salt['pillar.get']('features:toolbox', False) %}
base:
  'salt-master':
    - users
    - ntp
    - journald
    - hosts
{%- if wazuh %}
    - wazuh-agent
{%- endif %}
    - node-exporter
    - unattended-upgrades
    - patchmon-agent
    - healthchecks-ping
    - salt-minion
    - nfs-mount
    - salt-master
    - orch
    - openbao-snapshot
    - backup

  'homepage':
    - users
    - ntp
    - journald
    - hosts
{%- if wazuh %}
    - wazuh-agent
{%- endif %}
    - node-exporter
    - unattended-upgrades
    - patchmon-agent
    - healthchecks-ping
    - salt-minion
    - podman
    - cadvisor
    - alloy
    - homepage

  'monitoring':
    - users
    - ntp
    - journald
    - hosts
{%- if wazuh %}
    - wazuh-agent
{%- endif %}
    - node-exporter
    - unattended-upgrades
    - patchmon-agent
    - healthchecks-ping
    - salt-minion
    - podman
    - cadvisor
    - blackbox-exporter
    - loki
    - alloy
    - grafana
    - prometheus
    - alertmanager
{%- if toolbox %}
    - toolbox
{%- else %}
    - toolbox.disabled
{%- endif %}
    - infra-exporters
    - nfs-mount
    - backup

  'arrstack':
    - users
    - ntp
    - journald
    - hosts
{%- if wazuh %}
    - wazuh-agent
{%- endif %}
    - node-exporter
    - unattended-upgrades
    - patchmon-agent
    - healthchecks-ping
    - salt-minion
    - nfs-mount
    - podman
    - cadvisor
    - alloy
    - arrstack
    - seerr
    - backup

  'wazuh':
    - users
    - ntp
    - journald
    - hosts
    - node-exporter
    - unattended-upgrades
    - patchmon-agent
    - healthchecks-ping
    - salt-minion
    - wazuh
    - nfs-mount
    - backup

  'jellyfin':
    - users
    - ntp
    - journald
    - hosts
{%- if wazuh %}
    - wazuh-agent
{%- endif %}
    - node-exporter
    - unattended-upgrades
    - patchmon-agent
    - healthchecks-ping
    - salt-minion
    - nfs-mount
    - podman
    - cadvisor
    - alloy
    - jellyfin
    - ntfy
    - healthchecks
    - backup

  'forgejo':
    - users
    - ntp
    - journald
    - hosts
{%- if wazuh %}
    - wazuh-agent
{%- endif %}
    - node-exporter
    - unattended-upgrades
    - patchmon-agent
    - healthchecks-ping
    - salt-minion
    - nfs-mount
    - podman
    - cadvisor
    - alloy
    - forgejo
    - forgejo-runner
    - netbox
    - patchmon
    - tofu-state
    - backup

  # Verwaltungstunnel zu cloud-edge (WireGuard + nftables aus Tofu-cloud-init),
  # spaeter Tailscale-Subnet-Router. Keine Container, wie salt-master.
  'gateway':
    - users
    - ntp
    - journald
    - hosts
{%- if wazuh %}
    - wazuh-agent
{%- endif %}
    - node-exporter
    - unattended-upgrades
    - patchmon-agent
    - healthchecks-ping
    - salt-minion
    - nfs-mount
    - tailscale
    - backup

  # Caddy + Authentik (Zero-Trust/SSO), Container-Host.
  'edge':
    - users
    - ntp
    - journald
    - hosts
{%- if wazuh %}
    - wazuh-agent
{%- endif %}
    - node-exporter
    - unattended-upgrades
    - patchmon-agent
    - healthchecks-ping
    - salt-minion
    - nfs-mount
    - podman
    - cadvisor
    - alloy
    - caddy
    - authentik
    - backup

  # Nextcloud (+ Paperless-ngx and Syncthing, switched off for now), data on the NAS.
  'docs':
    - users
    - ntp
    - journald
    - hosts
{%- if wazuh %}
    - wazuh-agent
{%- endif %}
    - node-exporter
    - unattended-upgrades
    - patchmon-agent
    - healthchecks-ping
    - salt-minion
    - nfs-mount
    - podman
    - cadvisor
    - alloy
{%- if paperless %}
    - paperless
{%- else %}
    - paperless.disabled
{%- endif %}
    - nextcloud
    # Syncthing switched off 2026-12-15 (Nextcloud only; see syncthing.disabled).
    # - syncthing
    - syncthing.disabled
    - backrest
    - backup

  # Greenbone Community Edition: weekly LAN vulnerability scan (own VM, 6 GB).
  'greenbone':
    - users
    - ntp
    - journald
    - hosts
{%- if wazuh %}
    - wazuh-agent
{%- endif %}
    - node-exporter
    - unattended-upgrades
    - patchmon-agent
    - healthchecks-ping
    - salt-minion
    - nfs-mount
    - podman
    - cadvisor
    - alloy
    - greenbone
    - backup

  # OCI A1 (arm64), Headscale. Erreicht das LAN nur durch den WireGuard-Tunnel
  # ueber gateway (Freigaben dort); Mine/Scrapes ueber wg0 (pillar/cloud-edge.sls).
  'cloud-edge':
    - users
    - ntp
    - journald
    # No wazuh-agent: gateway doesn't forward 1514/1515 from the tunnel
    # (IaC-opentofu vms/gateway nftables; changing it means -replace).
    - node-exporter
    - unattended-upgrades
    - patchmon-agent
    - healthchecks-ping
    - salt-minion
    - podman
    - cadvisor
    - alloy
    - nfs-mount
    - headscale
    - backup

  # Targeting is by minion ID, which matches the Tofu VM `name` in
  # IaC-opentofu/vms/<name>/main.tf (set as hostname via cloud-init).
  # Formula names below resolve into ../formulas/<name>/ (gitfs merges
  # formulas/ and salt/ into one flat namespace — see root README).
  # Add one entry per VM as its formula is built out, e.g.:
  # '<minion-id>':
  #   - users
  #   - wazuh-agent
  #   - node-exporter
  #   - <formula>
