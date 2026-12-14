{% from "greenbone/map.jinja" import greenbone with context %}
{% from "podman/map.jinja" import podman with context %}

include:
  - greenbone.container

{#- Feed sync replaces upstream's data containers: greenbone-feed-sync pulls
   the community feeds (rsync) straight into the volumes gvmd and ospd-openvas
   read. gvmd/ospd-openvas notice new data on their own (their "Finished
   loading VTs" / "Updating SCAP info succeeded" log lines). The first sync
   is slow (GBs) — started in the background by greenbone-feed-initial. #}
{%- set fi = greenbone.images['greenbone-feed-sync'] %}

greenbone-feed-sync-script:
  file.managed:
    - name: /usr/local/sbin/greenbone-feed-sync
    - mode: '0755'
    - user: root
    - group: root
    - contents: |
        #!/bin/sh
        # Managed by Salt (formulas/greenbone) — do not edit.
        set -eu
        marker={{ greenbone.marker_dir }}/feed-synced
        vols="-v vt_data_vol:/var/lib/openvas/plugins \
          -v notus_data_vol:/var/lib/notus \
          -v scap_data_vol:/var/lib/gvm/scap-data \
          -v cert_data_vol:/var/lib/gvm/cert-data \
          -v data_objects_vol:/var/lib/gvm/data-objects/gvmd"
        run() {
          {{ podman.bin }} run --rm --userns host --user root $vols \
            --entrypoint greenbone-feed-sync \
            {{ fi.image }}:{{ fi.tag }} --user root --group root --type "$1"
        }
        # root + own entrypoint: the image's entrypoint drops to the gvm user,
        # which can't write the (root-owned) named volumes.
        # nasl: rsync itself, same flags as the tool. The tool's python wrapper
        # grows to 5+ GB (OOM on a 6 GB VM) while rsync needs ~10 MB.
        run_nasl() {
          {{ podman.bin }} run --rm --userns host --user root $vols --entrypoint rsync \
            {{ fi.image }}:{{ fi.tag }} \
            --links --times --omit-dir-times --recursive --partial -q --delete \
            --perms --chmod=Fugo+r,Fug+w,Dugo-s,Dugo+rx,Dug+w \
            --copy-unsafe-links --hard-links \
            {{ greenbone.nasl_url }} /var/lib/openvas/plugins
        }
        for type in nasl notus scap cert gvmd-data; do
          echo "greenbone-feed-sync: $type"
          if [ "$type" = nasl ]; then run_nasl; else run "$type"; fi
        done
        touch "$marker"
    - require:
      - cmd: greenbone-image-greenbone-feed-sync
      - file: greenbone-marker-dir

greenbone-feed-sync-service:
  file.managed:
    - name: /etc/systemd/system/greenbone-feed-sync.service
    - mode: '0644'
    - user: root
    - group: root
    - contents: |
        # Managed by Salt (formulas/greenbone) — do not edit.
        [Unit]
        Description=Greenbone community feed sync
        Wants=network-online.target
        After=network-online.target

        [Service]
        Type=oneshot
        ExecStart=/usr/local/sbin/greenbone-feed-sync
        TimeoutStartSec=3h

greenbone-feed-sync-timer:
  file.managed:
    - name: /etc/systemd/system/greenbone-feed-sync.timer
    - mode: '0644'
    - user: root
    - group: root
    - contents: |
        # Managed by Salt (formulas/greenbone) — do not edit.
        [Unit]
        Description=Greenbone community feed sync, daily

        [Timer]
        OnCalendar={{ greenbone.feed_on_calendar }}
        RandomizedDelaySec={{ greenbone.feed_randomized_delay }}
        Persistent=true

        [Install]
        WantedBy=timers.target

greenbone-feed-daemon-reload:
  cmd.run:
    - name: systemctl daemon-reload
    - onchanges:
      - file: greenbone-feed-sync-service
      - file: greenbone-feed-sync-timer

greenbone-feed-sync-timer-running:
  service.running:
    - name: greenbone-feed-sync.timer
    - enable: True
    - require:
      - cmd: greenbone-feed-daemon-reload
      - file: greenbone-feed-sync-script
    - watch:
      - file: greenbone-feed-sync-timer

{#- First sync right away, in the background (no waiting for 12:00); the
   marker appears when a run finished, a failed run is retried by the next
   apply. #}
greenbone-feed-initial:
  cmd.run:
    - name: systemctl start --no-block greenbone-feed-sync.service
    - creates: {{ greenbone.marker_dir }}/feed-synced
    - require:
      - service: greenbone-feed-sync-timer-running
