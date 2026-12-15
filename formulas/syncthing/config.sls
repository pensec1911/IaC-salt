{% from "syncthing/map.jinja" import syncthing with context %}

syncthing-base-dir:
  file.directory:
    - name: {{ syncthing.base_dir }}
    - user: root
    - group: root
    - mode: '0755'
    - makedirs: True

{#- Written by the container (uid mapped 1:1): config.xml, keys, index DB. #}
syncthing-config-dir:
  file.directory:
    - name: {{ syncthing.config_dir }}
    - user: {{ syncthing.uid }}
    - group: {{ syncthing.gid }}
    - mode: '0700'
    - require:
      - file: syncthing-base-dir
      - user: user-syncthing
