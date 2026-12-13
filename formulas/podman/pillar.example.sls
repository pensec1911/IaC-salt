# Optional overrides for formulas/podman. Everything has a working default
# (podman/map.jinja) — only set what you need to change.
podman:
  lookup:
    pkgs: [podman, crun, netavark, aardvark-dns, catatonit]
    quadlet_dir: /etc/containers/systemd
    log_driver: journald
    firewall_driver: nftables
    # Range for --userns=auto. Must not overlap the login accounts' ranges
    # (100000+, written by useradd).
    subid:
      name: containers
      start: 2147483647
      size: 2147483648
    # Stopped and disabled on a host that still has Docker (podman.migrate).
    docker_units: [docker.socket, docker.service, containerd.service]
    prune:
      after_apply: true          # prune at the end of every apply (README "Day to day")
    disk_guard:                  # README "Disk guard"
      path: /
      threshold_percent: 80      # used percent that starts the cleanup
      interval: 10min
      apt_clean: true
      hooks_dir: /etc/disk-guard.d
    # Defaults for every container spec (README "Container spec"). Per
    # container, use the owning formula's <formula>:lookup:podman instead.
    container:
      stop_timeout: 60
      timeout_start_sec: 900
