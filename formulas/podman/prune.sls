{% from "podman/map.jinja" import podman with context %}

{#- Weekly removal of images nothing references (map.jinja prune). Old tags
   pile up after every bump; on forgejo they filled the root disk
   (2026-11-26). Only the timer is enabled; the service is a oneshot. #}
{#- Formulas that start images outside Quadlet (podman run) drop a file
   here: one image ref per line, kept by the prune. #}
podman-prune-keep-dir:
  file.directory:
    - name: {{ podman.prune.keep_dir }}
    - user: root
    - group: root
    - mode: '0755'
    - makedirs: True

podman-prune-script:
  file.managed:
    - name: {{ podman.prune.script }}
    - source: salt://podman/files/podman-prune.sh.j2
    - template: jinja
    - user: root
    - group: root
    - mode: '0755'
    - require:
      - pkg: podman-packages

{%- for kind in ['service', 'timer'] %}

podman-prune-{{ kind }}:
  file.managed:
    - name: /etc/systemd/system/podman-prune.{{ kind }}
    - source: salt://podman/files/podman-prune.{{ kind }}.j2
    - template: jinja
    - user: root
    - group: root
    - mode: '0644'
{%- endfor %}

{%- if podman.prune.after_apply %}
{#- After the apply's last state, i.e. after every unit restarted onto its new
   image: remove what the weekly run would remove. onlyif the dry run finds
   something, so a converged host reports nothing (no drift noise) and
   a dry run (test=True) only shows it while old images really are there. #}
podman-prune-after-apply:
  cmd.run:
    - name: {{ podman.prune.script }} {{ podman.quadlet_dir }} {{ podman.prune.keep_dir }}
    - onlyif: {{ podman.prune.script }} {{ podman.quadlet_dir }} {{ podman.prune.keep_dir }} --dry-run | grep -q '^would remove'
    - order: last
    - require:
      - file: podman-prune-script
{%- endif %}

podman-prune-daemon-reload:
  cmd.run:
    - name: systemctl daemon-reload
    - onchanges:
      - file: podman-prune-service
      - file: podman-prune-timer

podman-prune-timer-running:
  service.running:
    - name: podman-prune.timer
    - enable: True
    - require:
      - file: podman-prune-script
      - cmd: podman-prune-daemon-reload
