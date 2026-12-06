#!/usr/bin/env bash
# scripts/lib/guards.sh
# Shared, fail-closed guards. Source this file; do not execute it.
#
# Contract:
#   - every guard is read-only;
#   - a guard failure terminates the caller (non-zero exit);
#   - no guard ever falls back to another path.

# shellcheck shell=bash

die() {
    printf 'FATAL: %s\n' "$*" >&2
    exit 1
}

note() {
    printf '  - %s\n' "$*" >&2
}

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

require_env() {
    local name
    for name in "$@"; do
        [[ -n "${!name:-}" ]] || die "required environment variable is empty: $name"
    done
}

# Verify that a path is a real mount point of the expected filesystem and UUID.
_guard_mount() {
    local path="$1" expected_uuid="$2" expected_fstype="$3" label="$4"
    local source fstype uuid

    mountpoint -q -- "$path" || die "$label: $path is not a mount point"
    source="$(findmnt -n -o SOURCE --target "$path")"
    fstype="$(findmnt -n -o FSTYPE --target "$path")"
    uuid="$(findmnt -n -o UUID --target "$path")"

    [[ "$source" == /dev/* ]] || die "$label: $path is backed by a non-block source ($source)"
    [[ "$fstype" == "$expected_fstype" ]] || die "$label: $path has fstype '$fstype', expected '$expected_fstype'"
    [[ "$uuid" == "$expected_uuid" ]] || die "$label: UUID mismatch for $path (observed '$uuid')"
    [[ -w "$path" ]] || die "$label: $path is not writable by $(id -un)"

    note "$label: $path -> $source ($fstype, $uuid)"
}

# /sda must be the protected ext4 data disk.
guard_sda() {
    require_env SDA_UUID
    _guard_mount /sda "${SDA_UUID}" ext4 "/sda"
}

# The cold backup disk must be mounted, ext4, UUID-matched, and not the system
# or data disk. Fails closed when the disk is absent.
guard_cold_disk() {
    require_env COLD_BACKUP_UUID COLD_BACKUP_MOUNTPOINT SDA_UUID
    local mountpoint_path uuid fstype avail_bytes min_bytes repo

    mountpoint_path="${COLD_BACKUP_MOUNTPOINT}"
    [[ "$mountpoint_path" == /* ]] || die "COLD_BACKUP_MOUNTPOINT must be absolute"
    [[ "$mountpoint_path" != "/" ]] || die "refusing to use / as the cold backup disk"
    [[ "$mountpoint_path" != "/sda" ]] || die "refusing to use /sda as the cold backup disk"
    [[ "$mountpoint_path" != /sda/* ]] || die "refusing to use a path under /sda as the cold backup disk"

    mountpoint -q -- "$mountpoint_path" || die "cold backup disk is not mounted at $mountpoint_path"
    fstype="$(findmnt -n -o FSTYPE --target "$mountpoint_path")"
    uuid="$(findmnt -n -o UUID --target "$mountpoint_path")"
    [[ "$fstype" == ext4 ]] || die "cold backup disk fstype is '$fstype', expected ext4"
    [[ "$uuid" == "$COLD_BACKUP_UUID" ]] || die "cold backup disk UUID mismatch (observed '$uuid')"

    # The repository must live *inside* the mounted disk, after symlink resolution.
    repo="${RESTIC_REPOSITORY:-$mountpoint_path/restic/homelab}"
    case "$(realpath -m -- "$repo")" in
        "$(realpath -m -- "$mountpoint_path")"/*) : ;;
        *) die "RESTIC_REPOSITORY ($repo) is outside $mountpoint_path" ;;
    esac

    # Free-space guard (bytes).
    min_bytes=$(( ${BACKUP_MIN_FREE_GB:-20} * 1024 * 1024 * 1024 ))
    avail_bytes="$(df -P -B1 --output=avail -- "$mountpoint_path" | awk 'NR==2 {print $1}')"
    [[ "$avail_bytes" =~ ^[0-9]+$ ]] || die "could not read free space on $mountpoint_path"
    (( avail_bytes >= min_bytes )) || die "cold backup disk has less than ${BACKUP_MIN_FREE_GB:-20} GiB free"

    note "cold backup disk: $mountpoint_path ($fstype, $uuid, $((avail_bytes/1024/1024/1024)) GiB free)"
}

# Refuse to write a staging path outside /sda/backups/staging.
guard_staging() {
    local staging="$1"
    case "$(realpath -m -- "$staging")" in
        /sda/backups/staging|/sda/backups/staging/*) : ;;
        *) die "refusing unexpected staging path: $staging" ;;
    esac
}
