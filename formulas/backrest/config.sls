{% from "backrest/map.jinja" import backrest with context %}

{#- A blank or unresolved secret would leave Backrest without a login or
   without access to the repos — fail instead (an unresolved sdb reference
   reaches here as the URI). #}
{#- name in /run/secrets -> value (pillar, i.e. OpenBao). #}
{%- set secrets = {} %}
{%- do secrets.update({'admin-password-hash': backrest.admin_password_hash}) %}
{%- do secrets.update({'repo-password': backrest.repo_password}) %}{#- secret-scan: allow (variable, not a value) #}
{%- set bad = [] %}
{%- for name, value in secrets | dictsort %}
{%-   if not value or value.startswith('sdb://') %}{% do bad.append(name) %}{% endif %}
{%- endfor %}
{%- if not backrest.repos %}{% do bad.append('repos') %}{% endif %}

backrest-config-valid:
{%- if bad %}
  test.fail_without_changes:
    - name: "backrest:lookup empty or unresolved: {{ bad | join(', ') }} — OpenBao backrest/admin + restic/repo, repos list (README)"
{%- else %}
  test.succeed_without_changes:
    - name: backrest:lookup secrets and repos are set
{%- endif %}

backrest-base-dir:
  file.directory:
    - name: {{ backrest.base_dir }}
    - user: root
    - group: root
    - mode: '0755'
    - makedirs: True

{#- Written by the container (uid mapped 1:1): oplog + jwt-secret, mutable
   config.json, restic cache, restore target. #}
{%- for name in ['data', 'config', 'cache', 'restore'] %}

backrest-{{ name }}-dir:
  file.directory:
    - name: {{ backrest[name ~ '_dir'] }}
    - user: {{ backrest.uid }}
    - group: {{ backrest.gid }}
    - mode: '0750'
    - require:
      - file: backrest-base-dir
{%- endfor %}

backrest-etc-dir:
  file.directory:
    - name: {{ backrest.etc_dir }}
    - user: root
    - group: root
    - mode: '0755'

{#- Files bound one by one, 0444: the 0700 dir keeps host users out, the
   container reads them through "other". Backrest's ${file:} trims the
   trailing newline. #}
backrest-secrets-dir:
  file.directory:
    - name: {{ backrest.secrets_dir }}
    - user: root
    - group: root
    - mode: '0700'
    - require:
      - file: backrest-etc-dir
{%- for name, value in secrets | dictsort %}

backrest-secret-{{ name }}:
  file.managed:
    - name: {{ backrest.secrets_dir }}/{{ name }}
    - contents: {{ value | yaml_encode }}
    - user: root
    - group: root
    - mode: '0444'
    - show_changes: False   # secret — keep it out of state output / job cache
    - require:
      - file: backrest-secrets-dir
      - test: backrest-config-valid
{%- endfor %}

{#- Declarative config (no secrets in it, only ${file:} references): one
   user, one repo per entry in repos, no plans, prune/check disabled, never
   initialize or unlock a repo (an unlock would break the nightly run's
   lock). #}
{%- set repos = [] %}
{%- for id in backrest.repos %}
{%-   do repos.append({
        'id': id,
        'uri': backrest.repo_path ~ '/' ~ id,
        'password': '${file:/run/secrets/repo-password}',
        'autoInitialize': False,
        'autoUnlock': False,
        'prunePolicy': {'schedule': {'disabled': True}},
        'checkPolicy': {'schedule': {'disabled': True}},
    }) %}
{%- endfor %}
{%- if backrest.auth_disabled %}
{%-   set auth = {'disabled': True} %}
{%- else %}
{%-   set auth = {'users': [{
        'name': backrest.admin_user,
        'passwordBcrypt': '${file:/run/secrets/admin-password-hash}',
    }]} %}
{%- endif %}
{%- set external = {
    'instance': backrest.instance,
    'auth': auth,
    'repos': repos,
    'plans': [],
} %}

backrest-external-config:
  file.managed:
    - name: {{ backrest.etc_dir }}/external.json
    - contents: |
        {{ external | json }}
    - user: root
    - group: root
    - mode: '0644'
    - require:
      - file: backrest-etc-dir
      - test: backrest-config-valid
