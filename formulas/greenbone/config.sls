{% from "greenbone/map.jinja" import greenbone with context %}

greenbone-base-dir:
  file.directory:
    - name: {{ greenbone.base_dir }}
    - user: root
    - group: root
    - mode: '0755'
    - makedirs: True

{#- 0700: holds the GMP password and the ntfy token. #}
greenbone-secrets-dir:
  file.directory:
    - name: {{ greenbone.secrets_dir }}
    - user: root
    - group: root
    - mode: '0700'
    - require:
      - file: greenbone-base-dir

greenbone-scripts-dir:
  file.directory:
    - name: {{ greenbone.scripts_dir }}
    - user: root
    - group: root
    - mode: '0755'
    - require:
      - file: greenbone-base-dir

{#- formulas/backup's pg_dump lands here (pillar/backup.sls). #}
greenbone-dump-dir:
  file.directory:
    - name: {{ greenbone.base_dir }}/dump
    - user: root
    - group: root
    - mode: '0700'
    - require:
      - file: greenbone-base-dir

{#- notify.py's list of reports already announced. #}
greenbone-state-dir:
  file.directory:
    - name: {{ greenbone.state_dir }}
    - user: root
    - group: root
    - mode: '0700'
    - require:
      - file: greenbone-base-dir

greenbone-marker-dir:
  file.directory:
    - name: {{ greenbone.marker_dir }}
    - user: root
    - group: root
    - mode: '0755'
    - makedirs: True

{#- Read from pillar inside the template, not passed as a state arg: those end
   up in the master's job cache. Empty file content = feature skipped. #}
greenbone-gmp-password:
  file.managed:
    - name: {{ greenbone.secrets_dir }}/gmp_password
    - source: salt://greenbone/files/secret.j2
    - template: jinja
    - context:
        key: admin_password
    - user: root
    - group: root
    - mode: '0600'
    - show_changes: False
    - require:
      - file: greenbone-secrets-dir

greenbone-ntfy-token:
  file.managed:
    - name: {{ greenbone.secrets_dir }}/ntfy_token
    - source: salt://greenbone/files/secret.j2
    - template: jinja
    - context:
        key: ntfy_token
    - user: root
    - group: root
    - mode: '0600'
    - show_changes: False
    - require:
      - file: greenbone-secrets-dir

{%- for script in ['notify.py'] %}

greenbone-script-{{ script }}:
  file.managed:
    - name: {{ greenbone.scripts_dir }}/{{ script }}
    - source: salt://greenbone/files/{{ script }}
    - user: root
    - group: root
    - mode: '0644'
    - require:
      - file: greenbone-scripts-dir
{%- endfor %}

greenbone-openvas-configure-script:
  file.managed:
    - name: {{ greenbone.scripts_dir }}/configure-openvas.sh
    - source: salt://greenbone/files/configure-openvas.sh
    - user: root
    - group: root
    - mode: '0644'
    - require:
      - file: greenbone-scripts-dir

greenbone-gmp-config:
  file.serialize:
    - name: {{ greenbone.scripts_dir }}/config.json
    - dataset: {{ {
        'admin_user': greenbone.admin_user,
        'ntfy_url': greenbone.ntfy_url,
        'ntfy_topic': greenbone.ntfy_topic,
      } | json }}
    - serializer: json
    - user: root
    - group: root
    - mode: '0644'
    - require:
      - file: greenbone-scripts-dir
