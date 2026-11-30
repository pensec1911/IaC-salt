{% from "nextcloud/map.jinja" import nextcloud with context %}

{#- name in /run/secrets -> value (pillar, i.e. OpenBao). A blank or
   unresolved one (an unresolved sdb reference reaches here as the URI)
   would install Nextcloud with an empty admin or DB password — fail
   instead. #}
{%- set secrets = {} %}
{%- do secrets.update({'admin_password': nextcloud.admin_password}) %}{#- secret-scan: allow (variable, not a value) #}
{%- do secrets.update({'db_password': nextcloud.db_password}) %}{#- secret-scan: allow (variable, not a value) #}
{%- set bad = [] %}
{%- for name, value in secrets | dictsort %}
{%-   if not value or value.startswith('sdb://') %}{% do bad.append(name) %}{% endif %}
{%- endfor %}
{%- if not nextcloud.url %}{% do bad.append('url') %}{% endif %}

nextcloud-config-valid:
{%- if bad %}
  test.fail_without_changes:
    - name: "nextcloud:lookup empty or unresolved: {{ bad | join(', ') }} — secrets in OpenBao nextcloud/app (README)"
{%- else %}
  test.succeed_without_changes:
    - name: nextcloud:lookup is complete
{%- endif %}

nextcloud-base-dir:
  file.directory:
    - name: {{ nextcloud.base_dir }}
    - user: root
    - group: root
    - mode: '0755'
    - makedirs: True

{#- html_dir: owned by uid — the container's root is a sub-UID on the host
   and could not write into a host-root dir; uid is mapped, so it can (with
   DAC_OVERRIDE). The entrypoint chowns the copied code to the same uid. #}
nextcloud-html-dir:
  file.directory:
    - name: {{ nextcloud.html_dir }}
    - user: {{ nextcloud.uid }}
    - group: {{ nextcloud.gid }}
    - mode: '0750'
    - require:
      - file: nextcloud-base-dir

{#- postgres/valkey: owner left to the containers (:U). Only create. #}
{%- for name, dir in [('postgres', nextcloud.postgres_dir), ('valkey', nextcloud.valkey_dir)] %}

nextcloud-{{ name }}-dir:
  file.directory:
    - name: {{ dir }}
    - require:
      - file: nextcloud-base-dir
{%- endfor %}

nextcloud-dump-dir:
  file.directory:
    - name: {{ nextcloud.dump_dir }}
    - user: root
    - group: root
    - mode: '0700'
    - require:
      - file: nextcloud-base-dir

{#- User files. Nextcloud insists on 0770. On the NFS share created as
   uid/gid directly — the NAS squashes root (as formulas/paperless). #}
nextcloud-data-dir:
{%- if nextcloud.nfs_mount %}
  cmd.run:
    - name: setpriv --reuid={{ nextcloud.uid }} --regid={{ nextcloud.gid }} --clear-groups install -d -m 0770 {{ nextcloud.data_dir }}
    - creates: {{ nextcloud.data_dir }}
    - require:
      - mount: nfs-mount-{{ nextcloud.nfs_mount }}
{%- else %}
  file.directory:
    - name: {{ nextcloud.data_dir }}
    - user: {{ nextcloud.uid }}
    - group: {{ nextcloud.gid }}
    - mode: '0770'
    - makedirs: True
{%- endif %}

{#- Files bound one by one, 0444: postgres runs as a sub-UID. The 0700 dir
   keeps host users out. No trailing newline — *_FILE takes the content as
   is. #}
nextcloud-secrets-dir:
  file.directory:
    - name: {{ nextcloud.secrets_dir }}
    - user: root
    - group: root
    - mode: '0700'
    - require:
      - file: nextcloud-base-dir
{%- for name, value in secrets | dictsort %}

nextcloud-secret-{{ name }}:
  file.managed:
    - name: {{ nextcloud.secrets_dir }}/{{ name }}
    - contents: {{ value | yaml_encode }}
    - contents_newline: False
    - user: root
    - group: root
    - mode: '0444'
    - show_changes: False   # secret — keep it out of state output / job cache
    - require:
      - file: nextcloud-secrets-dir
      - test: nextcloud-config-valid
{%- endfor %}

{#- /docker-entrypoint-hooks.d/post-installation: runs once, as www-data,
   right after the first start installed Nextcloud. Read-only, root-owned,
   executable for everyone (the image only runs *.sh with x bit). #}
nextcloud-hooks-dir:
  file.directory:
    - name: {{ nextcloud.hooks_dir }}/post-installation
    - user: root
    - group: root
    - mode: '0755'
    - makedirs: True
    - require:
      - file: nextcloud-base-dir

nextcloud-hook-post-installation:
  file.managed:
    - name: {{ nextcloud.hooks_dir }}/post-installation/10-salt.sh
    - source: salt://nextcloud/files/post-installation.sh.j2
    - template: jinja
    - user: root
    - group: root
    - mode: '0755'
    - require:
      - file: nextcloud-hooks-dir
