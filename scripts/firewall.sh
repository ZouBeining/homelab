#!/usr/bin/env bash
# scripts/firewall.sh
# Apply the HomeLab firewalld zones. Idempotent. Requires root.
# Review the plan with --dry-run first; a firewall change is approval-gated.

set -Eeuo pipefail

HOMELAB_ENV="${HOMELAB_ENV:-/sda/appdata/homelab.env}"
DRY_RUN=0
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1

[[ $EUID -eq 0 ]] || { printf 'must run as root\n' >&2; exit 1; }
[[ -r "$HOMELAB_ENV" ]] || { printf 'cannot read %s\n' "$HOMELAB_ENV" >&2; exit 1; }
set -a
# shellcheck disable=SC1090
. "$HOMELAB_ENV"
set +a
[[ -n "${LAN_SUBNET:-}" ]] || { printf 'LAN_SUBNET is empty\n' >&2; exit 1; }

run() {
    if (( DRY_RUN )); then
        printf '+ %s\n' "$*"
    else
        "$@"
    fi
}

ensure_zone() {
    local zone="$1"
    if firewall-cmd --permanent --get-zones | tr ' ' '\n' | grep -qx "$zone"; then
        printf 'zone exists: %s\n' "$zone"
    else
        run firewall-cmd --permanent --new-zone="$zone"
    fi
}

ensure_zone homelab-lan
ensure_zone homelab-tailscale
ensure_zone homelab-monitoring

run firewall-cmd --permanent --zone=homelab-lan --add-source="${LAN_SUBNET}"
for svc in ssh dns http https; do
    run firewall-cmd --permanent --zone=homelab-lan --add-service="$svc"
done
run firewall-cmd --permanent --zone=homelab-lan --add-port=9090/tcp

run firewall-cmd --permanent --zone=homelab-tailscale --add-interface=tailscale0
for svc in ssh dns http https; do
    run firewall-cmd --permanent --zone=homelab-tailscale --add-service="$svc"
done
run firewall-cmd --permanent --zone=homelab-tailscale --add-port=9090/tcp

# Native exporters listen on ${LAN_SERVER_IP} but only the monitoring subnet may
# reach them; Prometheus is the only consumer.
[[ -n "${MONITORING_SUBNET:-}" ]] || { printf 'MONITORING_SUBNET is empty\n' >&2; exit 1; }
run firewall-cmd --permanent --zone=homelab-monitoring --add-source="${MONITORING_SUBNET}"
for port in 9100 9115 9558 9633 9882; do
    run firewall-cmd --permanent --zone=homelab-monitoring --add-port="${port}/tcp"
done

run firewall-cmd --permanent --set-default-zone=drop
run firewall-cmd --reload
run firewall-cmd --list-all-zones
