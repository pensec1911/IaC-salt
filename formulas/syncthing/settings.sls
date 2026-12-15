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
   (tailnet) — add it per device in the GUI (README).

   v2's CLI wants --gui-address and --gui-apikey. The key is Syncthing's own,
   generated into config.xml at first start; the wrapper reads it inside the
   container per call, so it never reaches Salt, the job cache or the repo. #}
syncthing-cli-wrapper:
  file.managed:
    - name: {{ syncthing.base_dir }}/cli
    - user: root
    - group: root
    - mode: '0755'
    - require:
      - file: syncthing-base-dir
    - contents: |
        #!/bin/sh
        exec podman exec {{ syncthing.container_name }} sh -c '
          K=$(sed -n "s:.*<apikey>\(.*\)</apikey>.*:\1:p" /var/syncthing/config/config.xml | head -1)
          exec syncthing cli --gui-address=http://127.0.0.1:8384 --gui-apikey="$K" "$@"' sh "$@"

{%- set cli = syncthing.base_dir ~ '/cli' %}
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
    - name: {{ cli }} config {{ section }} {{ key }} set {{ value }}
    - unless: test "$({{ cli }} config {{ section }} {{ key }} get)" = "{{ value }}"
    - retry:
        attempts: 6
        interval: 5
    - require:
      - service: syncthing-container
      - file: syncthing-cli-wrapper
{%- endfor %}
