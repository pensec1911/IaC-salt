{% from "syncthing/map.jinja" import syncthing with context %}

include:
  - syncthing.container

{#- Closed-network posture, set through Syncthing's own CLI in the running
   container (config.xml is Syncthing's to write — device IDs, folders —
   so Salt never replaces it). Idempotent: `unless` compares the current
   value. Local discovery stays on (LAN peers); global discovery, relays and
   NAT traversal go off, so nothing is announced to or relayed by third
   parties. insecure-skip-host-check: the GUI is only reached through edge
   with its own Host name. Peers outside the LAN dial the VM's address
   (tailnet) — add it per device in the GUI (README). #}
{%- set st = 'podman exec ' ~ syncthing.container_name ~ ' syncthing cli --home /var/syncthing/config' %}
{%- set opts = [
    ('options', 'global-ann-enabled', 'false'),
    ('options', 'relays-enabled', 'false'),
    ('options', 'natenabled', 'false'),
    ('options', 'start-browser', 'false'),
    ('options', 'uraccepted', '-1'),
    ('gui', 'insecure-skip-host-check', 'true'),
] %}
{%- for section, key, value in opts %}

syncthing-setting-{{ key }}:
  cmd.run:
    - name: {{ st }} config {{ section }} {{ key }} set {{ value }}
    - unless: test "$({{ st }} config {{ section }} {{ key }} get)" = "{{ value }}"
    - retry:
        attempts: 6
        interval: 5
    - require:
      - service: syncthing-container
{%- endfor %}
