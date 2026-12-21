{%- from 'features.jinja' import features %}
users:
  accounts:
    # Pinned uid/gid — must match arrstack:lookup:puid/pgid below. See
    # formulas/arrstack/README.md "Dedicated user".
    - name: media
      system: true
      shell: /usr/sbin/nologin
      home: /var/lib/media
      uid: 970
      gid: 970

arrstack:
  lookup:
    puid: 970
    pgid: 970

    # No own login in the WebUIs: Authentik's forward auth in front (edge
    # route auth: forward) is the login, the Proxmox firewall lets only
    # edge + monitoring reach the ports. API keys stay required. Decided
    # 2026-12-13 (before: app login as a second layer). Bazarr and
    # qBittorrent own their config files — manual steps, README "Login".
    sonarr:
      auth_method: External
    radarr:
      auth_method: External
    prowlarr:
      auth_method: External

    gluetun:
      vpn_service_provider: protonvpn
      wireguard_private_key: {{ salt['sdb.get']('sdb://osvault/homelab/data/gluetun/proton?private_key') | yaml_encode }}
      wireguard_addresses: "10.2.0.2/32"   # IPv4 only from the Proton config — gluetun has no IPv6 in this container and refuses to start with a v6 address
      server_countries: "Switzerland"
      port_forwarding: true   # Proton config generated with NAT-PMP on

    # features.slskd (pillar/features.jinja); off = container stopped, unit
    # removed, data kept. Credentials only fetched while on.
    slskd:
      enabled: {{ features.slskd }}
{%- if features.slskd %}
      soulseek_username: {{ salt['sdb.get']('sdb://osvault/homelab/data/slskd/credentials?soulseek_username') | yaml_encode }}
      soulseek_password: {{ salt['sdb.get']('sdb://osvault/homelab/data/slskd/credentials?soulseek_password') | yaml_encode }}
      web_username: {{ salt['sdb.get']('sdb://osvault/homelab/data/slskd/credentials?web_username') | yaml_encode }}
      web_password: {{ salt['sdb.get']('sdb://osvault/homelab/data/slskd/credentials?web_password') | yaml_encode }}
{%- endif %}

    # features.autobrr (pillar/features.jinja); off = container stopped, unit
    # removed, data kept. Trackers, filters and the login are set in its UI
    # (formulas/arrstack/README.md "autobrr") — nothing secret here.
    autobrr:
      enabled: {{ features.autobrr }}

    # features.cross_seed (pillar/features.jinja); off = container stopped,
    # unit removed, data kept. The Prowlarr API key is only fetched while on
    # (OpenBao step: .claude/docs/secrets.md). indexers = Prowlarr indexer
    # ids of the private trackers that allow cross-seeding (7 Darkpeers,
    # 6 DreadVault, 5 DigitalCore) — never a public tracker.
    cross_seed:
      enabled: {{ features.cross_seed }}
{%- if features.cross_seed %}
      indexers: [5, 6, 7]
      action: inject   # save = only write .torrent files (formula default); inject = hardlink + add to qBittorrent
      prowlarr_api_key: {{ salt['sdb.get']('sdb://osvault/homelab/data/prowlarr/api?api_key') | yaml_encode }}
{%- endif %}
