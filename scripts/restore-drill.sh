#!/usr/bin/env bash
# scripts/restore-drill.sh
# Restore a selected path from the latest or a named Restic snapshot into
# /sda/restore-drill/<date>-<time>/. Never writes to production paths.
#
# Usage:
#   sudo scripts/restore-drill.sh --path /sda/appdata/grafana
#   sudo scripts/restore-drill.sh --path /sda/data/nextcloud --snapshot <id>

set -Eeuo pipefail
umask 077

HOMELAB_ENV="${HOMELAB_ENV:-/sda/appdata/homelab.env}"
[[ $EUID -eq 0 ]] || { printf 'must run as root\n' >&2; exit 1; }
set -a
# shellcheck disable=SC1090
. "$HOMELAB_ENV"
set +a

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/guards.sh
. "$SCRIPT_DIR/lib/guards.sh"

TARGET_PATH=""
SNAPSHOT="latest"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --path) TARGET_PATH="${2:?}"; shift 2 ;;
        --snapshot) SNAPSHOT="${2:?}"; shift 2 ;;
        -h|--help) sed -n '1,14p' "$0"; exit 0 ;;
        *) printf 'unknown argument: %s\n' "$1" >&2; exit 2 ;;
    esac
done

[[ -n "$TARGET_PATH" ]] || { printf '--path is required\n' >&2; exit 2; }
case "$TARGET_PATH" in
    /sda/appdata/*|/sda/data/*) : ;;
    *) die "refusing to drill a path outside /sda/appdata or /sda/data" ;;
esac

guard_sda
guard_cold_disk

RESTIC=(restic -r "$RESTIC_REPOSITORY" --password-file /etc/restic/repository-key)
DEST="/sda/restore-drill/$(date +%Y%m%d-%H%M%S)"

[[ ! -e "$DEST" ]] || die "drill destination already exists: $DEST"
install -d -m 0700 -- "$DEST"

printf 'Restoring %s from snapshot %s\n' "$TARGET_PATH" "$SNAPSHOT"
"${RESTIC[@]}" restore "$SNAPSHOT" --target "$DEST" --include "$TARGET_PATH"

restored_root="$DEST$TARGET_PATH"
[[ -e "$restored_root" ]] || die "restored path not found: $restored_root"

printf '\nRestored tree:\n'
find "$restored_root" -maxdepth 1 -printf '%M %u:%g %s %p\n' | head -20
printf '\nFile count: %s\n' "$(find "$restored_root" -type f | wc -l)"
printf 'Total size: %s\n' "$(du -sh "$restored_root" | cut -f1)"

printf '\nDrill destination: %s\n' "$DEST"
printf 'Inspect/compare it, then remove it manually (it is not production data).\n'
printf 'Record date, snapshot, path and result in docs/acceptance.md.\n'

# Record the drill success for the RestoreDrillOverdue alert.
metrics_dir="/var/lib/node_exporter/textfile"
if [[ -d "$metrics_dir" ]]; then
    tmp="$(mktemp "$metrics_dir/.homelab_restore_drill.XXXXXX")"
    {
        printf '# HELP homelab_restore_drill_last_success_timestamp_seconds Last successful drill.\n'
        printf '# TYPE homelab_restore_drill_last_success_timestamp_seconds gauge\n'
        printf 'homelab_restore_drill_last_success_timestamp_seconds %s\n' "$(date +%s)"
    } > "$tmp"
    chmod 0644 "$tmp"
    mv -f -- "$tmp" "$metrics_dir/homelab_restore_drill.prom"
fi
