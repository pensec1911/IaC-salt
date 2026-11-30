{% from "nextcloud/map.jinja" import nextcloud with context %}

{#- Nextcloud's background jobs (cron.php) every cron_interval, run inside
   the container as www-data. The post-installation hook switches
   Nextcloud to "Cron" mode. Only the timer is enabled; the service is a
   oneshot (as podman-prune). #}
include:
  - nextcloud.container

{%- for kind in ['service', 'timer'] %}

nextcloud-cron-{{ kind }}:
  file.managed:
    - name: /etc/systemd/system/nextcloud-cron.{{ kind }}
    - source: salt://nextcloud/files/nextcloud-cron.{{ kind }}.j2
    - template: jinja
    - user: root
    - group: root
    - mode: '0644'
{%- endfor %}

nextcloud-cron-daemon-reload:
  cmd.run:
    - name: systemctl daemon-reload
    - onchanges:
      - file: nextcloud-cron-service
      - file: nextcloud-cron-timer

nextcloud-cron-timer-running:
  service.running:
    - name: nextcloud-cron.timer
    - enable: True
    - require:
      - cmd: nextcloud-cron-daemon-reload
      - service: nextcloud-container
