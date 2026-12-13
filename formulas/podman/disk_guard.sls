{% from "podman/map.jinja" import podman with context %}

{#- Host-local disk guard (map.jinja disk_guard): a timer runs the script
   every `interval`; over the threshold it cleans up (apt cache, unreferenced
   images, hooks from other formulas). Deliberately a timer and not a
   `cmd.run onlyif df` in the highstate: that would show as drift in the
   hourly dry run and doesn't run hourly on arrstack/jellyfin at all. #}
{%- set dg = podman.disk_guard %}

{#- Formulas with their own cleanup drop an executable here (forgejo-runner:
   the dind prune). Run in name order. #}
podman-disk-guard-hooks-dir:
  file.directory:
    - name: {{ dg.hooks_dir }}
    - user: root
    - group: root
    - mode: '0755'
    - makedirs: True

podman-disk-guard-script:
  file.managed:
    - name: {{ dg.script }}
    - source: salt://podman/files/podman-disk-guard.py.j2
    - template: jinja
    - user: root
    - group: root
    - mode: '0755'
    - require:
      - file: podman-prune-script

{%- for kind in ['service', 'timer'] %}

podman-disk-guard-{{ kind }}:
  file.managed:
    - name: /etc/systemd/system/podman-disk-guard.{{ kind }}
    - source: salt://podman/files/podman-disk-guard.{{ kind }}.j2
    - template: jinja
    - user: root
    - group: root
    - mode: '0644'
{%- endfor %}

podman-disk-guard-daemon-reload:
  cmd.run:
    - name: systemctl daemon-reload
    - onchanges:
      - file: podman-disk-guard-service
      - file: podman-disk-guard-timer

podman-disk-guard-timer-running:
  service.running:
    - name: podman-disk-guard.timer
    - enable: True
    - require:
      - file: podman-disk-guard-script
      - file: podman-disk-guard-hooks-dir
      - cmd: podman-disk-guard-daemon-reload
    - watch:
      - file: podman-disk-guard-timer
