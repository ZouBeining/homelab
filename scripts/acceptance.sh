#!/usr/bin/env bash
# scripts/acceptance.sh
# Read-only evidence collector for the mechanical parts of docs/acceptance.md.
# It never changes the system. Manual gates (emails, Access, restores) remain
# manual by design.

set -u

PASS=0
FAIL=0
WARN=0

ok()   { PASS=$((PASS+1)); printf '  PASS  %s\n' "$*"; }
bad()  { FAIL=$((FAIL+1)); printf '  FAIL  %s\n' "$*"; }
warn() { WARN=$((WARN+1)); printf '  WARN  %s\n' "$*"; }
section() { printf '\n== %s ==\n' "$*"; }

cmd() { command -v "$1" >/dev/null 2>&1; }

section "System and storage"
if mountpoint -q /sda && [[ "$(findmnt -n -o FSTYPE /sda)" == ext4 ]]; then
    ok "/sda mount (ext4)"
else
    bad "/sda mount missing or not ext4"
fi
if [[ -n "$(findmnt -n -o UUID /sda 2>/dev/null)" ]]; then
    ok "/sda UUID present ($(findmnt -n -o UUID /sda))"
else
    bad "/sda UUID unavailable"
fi
if sudo -n btrfs subvolume list / >/dev/null 2>&1; then
    ok "Btrfs subvolumes readable"
else
    warn "cannot read Btrfs subvolumes without sudo"
fi

section "Accounts"
for user in podman vaultwarden network; do
    if getent passwd "$user" >/dev/null 2>&1; then
        ok "account $user exists"
    else
        warn "account $user missing"
    fi
done
for user in podman vaultwarden; do
    if grep -q "^${user}:" /etc/subuid 2>/dev/null && grep -q "^${user}:" /etc/subgid 2>/dev/null; then
        ok "subuid/subgid for $user"
    else
        bad "subuid/subgid missing for $user"
    fi
    if loginctl show-user "$user" --property=Linger 2>/dev/null | grep -q 'Linger=yes'; then
        ok "linger enabled for $user"
    else
        warn "linger not enabled for $user"
    fi
done

section "Permissions"
if find /sda/appdata /sda/data -maxdepth 2 -type d -perm 0777 2>/dev/null | grep -q .; then
    bad "world-writable directory under /sda/appdata or /sda/data"
else
    ok "no world-writable appdata/data directories"
fi

section "Quadlet units"
for unit in postgres nextcloud paperless-ngx vaultwarden; do
    if systemctl --user cat "$unit.service" >/dev/null 2>&1; then
        ok "rootless unit generated: $unit"
    else
        warn "rootless unit not visible: $unit"
    fi
done
if systemctl cat technitium.service >/dev/null 2>&1; then
    ok "rootful unit generated: technitium"
else
    warn "rootful unit not generated: technitium"
fi

section "Listeners"
LISTENERS="$(ss -lnt 2>/dev/null | awk 'NR>1 {print $4}' || true)"
for port in 80 443 22 9090; do
    if grep -qE "(:|\.)$port$" <<<"$LISTENERS"; then
        ok "listener $port"
    else
        warn "listener $port not found"
    fi
done
if grep -qE '0\.0\.0\.0:(5432|6379|1880|3000|8080|8081|8096|9187|9882)\b' <<<"$LISTENERS"; then
    bad "unexpected public database/app/exporter listener"
else
    ok "no database/app/exporter on 0.0.0.0"
fi
if ss -lnt 2>/dev/null | grep -q ':2375'; then
    bad "Podman API on TCP 2375"
else
    ok "Podman API not on TCP"
fi

section "Services"
for unit in caddy cloudflared technitium node-exporter blackbox-exporter systemd-exporter smartctl-exporter; do
    if systemctl is-active --quiet "$unit" 2>/dev/null; then
        ok "$unit active"
    else
        warn "$unit not active"
    fi
done

section "Firewall"
if cmd firewall-cmd && sudo -n firewall-cmd --state >/dev/null 2>&1; then
    zone="$(sudo -n firewall-cmd --get-default-zone)"
    if [[ "$zone" == drop ]]; then ok "default zone drop"; else warn "default zone is $zone"; fi
else
    warn "firewalld not queryable without sudo"
fi

section "Secrets (names only)"
for user in podman vaultwarden; do
    if sudo -n -u "$user" podman secret ls >/dev/null 2>&1; then
        n="$(sudo -n -u "$user" podman secret ls --format '{{.Name}}' | wc -l)"
        ok "$user secret store reachable ($n secrets)"
    else
        warn "cannot list $user secrets without sudo"
    fi
done

section "Backup"
if systemctl is-enabled --quiet restic-backup.timer 2>/dev/null; then
    ok "restic-backup.timer enabled"
else
    warn "restic-backup.timer not enabled"
fi
if [[ -f /var/lib/node_exporter/textfile/homelab_backup.prom ]]; then
    ok "backup metrics present"
else
    warn "backup metrics absent"
fi

section "Git hygiene"
if [[ -x ./scripts/secret-scan.sh ]]; then
    if ./scripts/secret-scan.sh >/dev/null 2>&1; then
        ok "secret scan clean"
    else
        bad "secret scan findings"
    fi
else
    warn "secret-scan.sh not executable"
fi

printf '\nSummary: PASS=%s FAIL=%s WARN=%s\n' "$PASS" "$FAIL" "$WARN"
printf 'WARN items are not passes. Complete manual gates in docs/acceptance.md.\n'
(( FAIL == 0 )) || exit 1
