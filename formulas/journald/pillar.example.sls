# Optional overrides for formulas/journald. Everything has a working default
# (journald/map.jinja) — only set what you need to change.
journald:
  lookup:
    dropin: /etc/systemd/journald.conf.d/10-homelab.conf
    max_use: 1G
