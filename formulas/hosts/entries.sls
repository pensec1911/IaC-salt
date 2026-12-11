{% from "hosts/map.jinja" import hosts with context %}

{#- One line per name, in a Salt-managed block. Not host.present: that puts
   every name of an IP on one line, and musl (Alpine images, e.g. homepage)
   reads only the first 512 bytes of a /etc/hosts line — names past that
   fall through to DNS (the *.ilpaa.xyz wildcard at Porkbun). #}
{%- if hosts.entries %}

{#- Lines with several names for a managed IP: the old host.present lines
   (and anything hand-added in that form). The block below has one name per
   line, so this never matches it. #}
{%- for entry in hosts.entries %}

hosts-{{ entry.ip }}-multi-name-lines:
  file.replace:
    - name: /etc/hosts
    - pattern: '^{{ entry.ip | regex_escape }}[ \t]+\S+[ \t]+\S.*\n'
    - repl: ''
    - require_in:
      - file: hosts-entries
{%- endfor %}

hosts-entries:
  file.blockreplace:
    - name: /etc/hosts
    - marker_start: '# BEGIN hosts formula (Salt) - do not edit'
    - marker_end: '# END hosts formula (Salt)'
    - content: |
{%- for entry in hosts.entries %}
{%- for name in entry.names %}
        {{ entry.ip }} {{ name }}
{%- endfor %}
{%- endfor %}
    - append_if_not_found: True

{%- else %}

hosts-none:
  test.nop
{%- endif %}

{#- Containers copy /etc/hosts when they start: restart the ones that must
   resolve the names (only if running — try-restart) whenever an entry
   changes. #}
{%- if hosts.entries and hosts.restart_units %}

hosts-restart-units:
  cmd.run:
    - name: systemctl try-restart {{ hosts.restart_units | join(' ') }}
    - onchanges:
      - file: hosts-entries
{%- for entry in hosts.entries %}
      - file: hosts-{{ entry.ip }}-multi-name-lines
{%- endfor %}
{%- endif %}
