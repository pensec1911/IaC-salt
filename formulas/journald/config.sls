{% from "journald/map.jinja" import journald with context %}

journald-dropin:
  file.managed:
    - name: {{ journald.dropin }}
    - user: root
    - group: root
    - mode: '0644'
    - makedirs: True
    - contents: |
        # Managed by Salt (formulas/journald) — do not edit.
        [Journal]
        SystemMaxUse={{ journald.max_use }}

{#- journald enforces the limit when it rotates; vacuum once on a change so
   the effect is immediate. SIGHUP-style reload is not enough for
   journald.conf, hence the restart. #}
journald-apply:
  cmd.run:
    - name: systemctl restart systemd-journald && journalctl --vacuum-size={{ journald.max_use }}
    - onchanges:
      - file: journald-dropin
