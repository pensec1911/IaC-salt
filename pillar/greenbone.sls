# Greenbone (formulas/greenbone) on the VM `greenbone` (.32):
# scans are made by hand in GSA, finished reports go to ntfy topic alerts-scan.
# Secrets are optional until their manual step is done (README): empty =
# notifications skipped, nothing fails.
{%- set pw = salt['sdb.get']('sdb://osvault/homelab/data/greenbone/admin?password') or '' %}
{%- set tok = salt['sdb.get']('sdb://osvault/homelab/data/ntfy/greenbone?token') or '' %}
greenbone:
  lookup:
    ntfy_url: "http://192.168.178.24:8090"
    ntfy_topic: alerts-scan
    admin_password: {{ pw | yaml_encode }}
    ntfy_token: {{ tok | yaml_encode }}
