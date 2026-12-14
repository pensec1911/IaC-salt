{% from "greenbone/map.jinja" import greenbone with context %}
{% from "podman/map.jinja" import podman with context %}

include:
  - greenbone.container

{#- Everything that talks GMP to gvmd runs in the gvm-tools image as a
   one-shot (`greenbone-gmp <script>`), over gvmd's unix socket. notify.py:
   new finished reports (of any task, also manual scans) -> ntfy. Skipped
   while the admin password / ntfy token aren't in OpenBao yet — README
   "Manual steps". Scans themselves are made by hand in GSA. #}
{%- set tools = greenbone.images['gvm-tools'] %}
{%- set pw = greenbone.admin_password | string %}
{%- set tok = greenbone.ntfy_token | string %}
{%- set has_login = pw and not pw.startswith('sdb://') %}
{%- set can_notify = has_login and tok.startswith('tk_') and greenbone.ntfy_url %}

greenbone-gmp-wrapper:
  file.managed:
    - name: /usr/local/sbin/greenbone-gmp
    - mode: '0755'
    - user: root
    - group: root
    - contents: |
        #!/bin/sh
        # Managed by Salt (formulas/greenbone) — do not edit.
        # usage: greenbone-gmp notify
        set -eu
        script="$1"
        exec {{ podman.bin }} run --rm --userns host --entrypoint python3 \
          -v gvmd_socket_vol:/run/gvmd \
          -v {{ greenbone.scripts_dir }}:/scripts:ro \
          -v {{ greenbone.secrets_dir }}:/secrets:ro \
          -v {{ greenbone.state_dir }}:/state \
          {{ tools.image }}:{{ tools.tag }} "/scripts/${script}.py"
    - require:
      - cmd: greenbone-image-gvm-tools

{%- if can_notify %}

greenbone-notify-service:
  file.managed:
    - name: /etc/systemd/system/greenbone-notify.service
    - mode: '0644'
    - user: root
    - group: root
    - contents: |
        # Managed by Salt (formulas/greenbone) — do not edit.
        [Unit]
        Description=Greenbone: announce finished scan reports on ntfy
        After=gvmd.service

        [Service]
        Type=oneshot
        ExecStart=/usr/local/sbin/greenbone-gmp notify
        TimeoutStartSec=10min

greenbone-notify-timer:
  file.managed:
    - name: /etc/systemd/system/greenbone-notify.timer
    - mode: '0644'
    - user: root
    - group: root
    - contents: |
        # Managed by Salt (formulas/greenbone) — do not edit.
        [Unit]
        Description=Greenbone: check for finished scan reports

        [Timer]
        OnBootSec=10min
        OnUnitActiveSec={{ greenbone.notify_interval }}

        [Install]
        WantedBy=timers.target

greenbone-notify-daemon-reload:
  cmd.run:
    - name: systemctl daemon-reload
    - onchanges:
      - file: greenbone-notify-service
      - file: greenbone-notify-timer

greenbone-notify-timer-running:
  service.running:
    - name: greenbone-notify.timer
    - enable: True
    - require:
      - cmd: greenbone-notify-daemon-reload
      - file: greenbone-gmp-wrapper
      - file: greenbone-ntfy-token
      - file: greenbone-script-notify.py
    - watch:
      - file: greenbone-notify-timer
{%- endif %}
