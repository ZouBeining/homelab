#!/usr/bin/env bash
# scripts/backup.sh
# Weekly encrypted Restic backup with a fail-closed cold-disk guard.
# Run as root (the systemd unit does). The disk must be mounted and UUID-matched.
#
# Required in the env file:
#   SDA_UUID, COLD_BACKUP_UUID, COLD_BACKUP_MOUNTPOINT, RESTIC_REPOSITORY
# Optional:
#   BACKUP_MIN_FREE_GB (default 20), HOMELAB_ENV, RESTIC_PASSWORD_FILE

set -Eeuo pipefail
umask 077

HOMELAB_ENV="${HOMELAB_ENV:-/sda/appdata/homelab.env}"
[[ $EUID -eq 0 ]] || { printf 'must run as root\n' >&2; exit 1; }
[[ -r "$HOMELAB_ENV" ]] || { printf 'cannot read %s\n' "$HOMELAB_ENV" >&2; exit 1; }

set -a
# shellcheck disable=SC1090
. "$HOMELAB_ENV"
set +a

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/guards.sh
. "$SCRIPT_DIR/lib/guards.sh"

require_cmd restic
require_cmd findmnt
require_cmd openssl

START_EPOCH="$(date +%s)"
STAMP="$(date +%Y%m%dT%H%M%S)"
STAGING="/sda/backups/staging/$STAMP"
METRICS_DIR="/var/lib/node_exporter/textfile"
STATUS_FILE="$METRICS_DIR/homelab_backup.prom"
RESTIC_PASSWORD_FILE="${RESTIC_PASSWORD_FILE:-/etc/restic/repository-key}"
RESTIC=(restic -r "$RESTIC_REPOSITORY" --password-file "$RESTIC_PASSWORD_FILE")
EXCLUDES="/etc/restic/excludes.txt"
export RESTIC_CACHE_DIR="${RESTIC_CACHE_DIR:-/sda/backups/restic-cache}"

mkdir -p -- "$METRICS_DIR"

write_metrics() {
    local exit_code="$1" size="${2:-0}" snap="${3:-}" tmp
    tmp="$(mktemp "$METRICS_DIR/.homelab_backup.XXXXXX")"
    {
        printf '# HELP homelab_backup_exit_code Last backup exit code (0=success).\n'
        printf '# TYPE homelab_backup_exit_code gauge\n'
        printf 'homelab_backup_exit_code %s\n' "$exit_code"
        printf '# HELP homelab_backup_last_success_timestamp_seconds Last successful backup.\n'
        printf '# TYPE homelab_backup_last_success_timestamp_seconds gauge\n'
        if [[ "$exit_code" -eq 0 ]]; then
            printf 'homelab_backup_last_success_timestamp_seconds %s\n' "$(date +%s)"
        else
            # Preserve the previous success value if it exists.
            local prev
            prev="$(grep -h '^homelab_backup_last_success_timestamp_seconds ' "$STATUS_FILE" 2>/dev/null | awk '{print $2}' || true)"
            printf 'homelab_backup_last_success_timestamp_seconds %s\n' "${prev:-0}"
        fi
        printf '# HELP homelab_backup_duration_seconds Duration of the last run.\n'
        printf '# TYPE homelab_backup_duration_seconds gauge\n'
        printf 'homelab_backup_duration_seconds %s\n' "$(( $(date +%s) - START_EPOCH ))"
        printf '# HELP homelab_backup_last_snapshot_size_bytes Size of the last snapshot.\n'
        printf '# TYPE homelab_backup_last_snapshot_size_bytes gauge\n'
        printf 'homelab_backup_last_snapshot_size_bytes %s\n' "$size"
        if [[ -n "$snap" ]]; then
            printf '# HELP homelab_backup_last_snapshot_info Last snapshot ID.\n'
            printf '# TYPE homelab_backup_last_snapshot_info gauge\n'
            printf 'homelab_backup_last_snapshot_info{snapshot="%s"} 1\n' "$snap"
        fi
    } > "$tmp"
    chmod 0644 "$tmp"
    mv -f -- "$tmp" "$STATUS_FILE"
}

on_error() {
    local rc=$?
    printf 'backup failed (rc=%s); staging kept at %s\n' "$rc" "$STAGING" >&2
    write_metrics 1 || true
    exit "$rc"
}
trap on_error ERR

guard_sda
guard_cold_disk
guard_staging "$STAGING"

install -d -m 0700 -- "$RESTIC_CACHE_DIR"
install -d -m 0700 -- "$STAGING"

dump_db() {
    local user="$1" container="$2" db="$3" out="$4"
    local size
    local runtime_dir="/run/user/$(id -u "$user")"
    runuser -u "$user" -- env XDG_RUNTIME_DIR="$runtime_dir" podman exec "$container" \
        pg_dump -Fc --no-owner --dbname="$db" > "$out"
    size="$(stat -c '%s' "$out")"
    (( size > 0 )) || die "database dump is empty: $out"
    printf 'dumped %-12s %s (%s bytes)\n' "$db" "$out" "$size"
}

printf '=== PostgreSQL dumps ===\n'
runuser -u podman -- env XDG_RUNTIME_DIR="/run/user/$(id -u podman)" podman exec postgres pg_dumpall --globals-only > "$STAGING/globals.sql"
[[ -s "$STAGING/globals.sql" ]] || die "globals dump is empty"
dump_db podman postgres nextcloud "$STAGING/nextcloud.dump"
dump_db podman postgres paperless "$STAGING/paperless.dump"

runuser -u vaultwarden -- env XDG_RUNTIME_DIR="/run/user/$(id -u vaultwarden)" podman exec vaultwarden-postgres \
    pg_dumpall --globals-only > "$STAGING/vaultwarden-globals.sql"
dump_db vaultwarden vaultwarden-postgres vaultwarden "$STAGING/vaultwarden.dump"

printf '\n=== Secret recovery manifest (no values) ===\n'
if [[ -f /sda/appdata/homelab-secrets-manifest.txt ]]; then
    cp -- /sda/appdata/homelab-secrets-manifest.txt "$STAGING/secrets-manifest.txt"
else
    printf 'WARNING: /sda/appdata/homelab-secrets-manifest.txt is missing\n' >&2
fi

printf '\n=== Restic backup ===\n'
BACKUP_JSON="$(mktemp)"
"${RESTIC[@]}" backup \
    /etc \
    /sda/appdata \
    /sda/data \
    "$STAGING" \
    --exclude-file "$EXCLUDES" \
    --tag homelab --tag "week $(date +%G-%V)" \
    --json > "$BACKUP_JSON"

SNAP_ID="$(sed -n 's/.*"snapshot_id":"\([^"]*\)".*/\1/p' "$BACKUP_JSON" | tail -n1)"
SNAP_SIZE="$(grep -o '"total_bytes_processed":[0-9]*' "$BACKUP_JSON" | tail -n1 | cut -d: -f2)"
rm -f -- "$BACKUP_JSON"
[[ -n "$SNAP_ID" ]] || die "could not determine snapshot ID"
printf 'snapshot: %s\n' "$SNAP_ID"

printf '\n=== Repository check (subset) ===\n'
"${RESTIC[@]}" check --read-data-subset=1/7

if [[ -n "${SNAP_SIZE:-}" ]]; then
    write_metrics 0 "$SNAP_SIZE" "$SNAP_ID"
else
    write_metrics 0 0 "$SNAP_ID"
fi

printf '\n=== Cleanup ===\n'
rm -rf -- "$STAGING"
printf 'backup completed in %ss\n' "$(( $(date +%s) - START_EPOCH ))"
