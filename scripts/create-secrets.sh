#!/usr/bin/env bash
# scripts/create-secrets.sh
# Create the Podman secrets defined in docs/security.md, in the correct
# per-user store. Values are generated or read silently; nothing is printed,
# written to history, or stored in Git.
#
# Run as `admin` (uses sudo). Re-running is safe: existing secrets are skipped.
# Rotation is a separate, recorded operation (delete + recreate + restart).

set -Eeuo pipefail
umask 077

WITH_NTFY=0
for arg in "$@"; do
    case "$arg" in
        --with-ntfy) WITH_NTFY=1 ;;
        -h|--help) sed -n '1,16p' "$0"; exit 0 ;;
        *) printf 'unknown argument: %s\n' "$arg" >&2; exit 2 ;;
    esac
done

require() { command -v "$1" >/dev/null 2>&1 || { printf 'missing: %s\n' "$1" >&2; exit 1; }; }
require sudo
require openssl

as_user() {
    local user="$1"; shift
    sudo -u "$user" env XDG_RUNTIME_DIR="/run/user/$(id -u "$user")" podman "$@"
}

exists() { as_user "$1" secret inspect "$2" >/dev/null 2>&1; }

create_random() {
    local user="$1" name="$2"
    if exists "$user" "$name"; then
        printf 'skip  %-12s %s\n' "$user" "$name"
        return 0
    fi
    openssl rand -hex 32 | as_user "$user" secret create "$name" - >/dev/null
    printf 'create %-11s %s\n' "$user" "$name"
}

create_value() {
    local user="$1" name="$2" value="$3"
    if exists "$user" "$name"; then
        printf 'skip  %-12s %s\n' "$user" "$name"
        return 0
    fi
    printf '%s' "$value" | as_user "$user" secret create "$name" - >/dev/null
    printf 'create %-11s %s\n' "$user" "$name"
}

prompt_secret() {
    local user="$1" name="$2" label="$3" value
    if exists "$user" "$name"; then
        printf 'skip  %-12s %s\n' "$user" "$name"
        return 0
    fi
    printf '%s: ' "$label" >&2
    read -r -s value
    printf '\n' >&2
    [[ -n "$value" ]] || { printf 'empty value, aborting\n' >&2; exit 1; }
    printf '%s' "$value" | as_user "$user" secret create "$name" - >/dev/null
    unset value
    printf 'create %-11s %s\n' "$user" "$name"
}

prompt_numeric() {
    local user="$1" name="$2" label="$3" value
    if exists "$user" "$name"; then
        printf 'skip  %-12s %s\n' "$user" "$name"
        return 0
    fi
    printf '%s (digits only): ' "$label" >&2
    read -r value
    [[ "$value" =~ ^[0-9]+$ ]] || { printf 'not a numeric chat id, aborting\n' >&2; exit 1; }
    printf '%s' "$value" | as_user "$user" secret create "$name" - >/dev/null
    unset value
    printf 'create %-11s %s\n' "$user" "$name"
}

printf 'HomeLab secret creation\n'
printf 'No secret value is displayed. Press Ctrl-C to abort.\n\n'

# --- podman user: shared PostgreSQL -----------------------------------------
create_random podman postgres-admin

if ! exists podman postgres-monitoring || ! exists podman postgres-exporter; then
    pg_mon_pw="$(openssl rand -hex 32)"
    create_value podman postgres-monitoring "$pg_mon_pw"
    create_value podman postgres-exporter \
        "postgresql://monitoring:${pg_mon_pw}@postgres:5432/postgres?sslmode=disable"
    unset pg_mon_pw
fi

# --- podman user: application databases -------------------------------------
create_random podman nextcloud-postgres
create_random podman paperless-ngx-postgres

# --- podman user: Valkey (one per app) --------------------------------------
create_random podman nextcloud-valkey

if ! exists podman paperless-ngx-valkey; then
    paperless_valkey_pw="$(openssl rand -hex 32)"
    create_value podman paperless-ngx-valkey \
        "redis://:${paperless_valkey_pw}@paperless-cache:6379/0"
    unset paperless_valkey_pw
fi

# --- podman user: application secrets ---------------------------------------
create_random podman paperless-ngx-secret-key
create_random podman grafana-secret-key
prompt_numeric podman telegram-chat "Telegram chat ID"
prompt_secret podman telegram-bot "Telegram Bot token"
prompt_secret podman grafana-admin "Grafana admin password (user-chosen)"

# --- podman user: SMTP (one Cloudflare Email Sending token per service) -----
printf '\nSMTP: enter the Cloudflare Email Sending token once; it is stored as\n'
printf 'four separate secrets. Leave blank to skip the SMTP secrets.\n'
smtp_token=""
printf 'Cloudflare Email Sending token: ' >&2
read -r -s smtp_token
printf '\n' >&2
if [[ -n "$smtp_token" ]]; then
    create_value podman nextcloud-smtp "$smtp_token"
    create_value podman paperless-ngx-smtp "$smtp_token"
    create_value podman alertmanager-smtp "$smtp_token"
    unset smtp_token
else
    printf 'skip SMTP secrets (create them later before Phase 4/6)\n'
fi

if (( WITH_NTFY )); then
    prompt_secret podman ntfy-auth "ntfy user:password or token (optional)"
fi

# --- rootful Technitium administrator --------------------------------------
if sudo podman secret inspect technitium-admin >/dev/null 2>&1; then
    printf 'skip  %-12s %s\n' root technitium-admin
else
    printf 'Technitium admin password (user-chosen): ' >&2
    read -r -s technitium_pw; printf '\n' >&2
    [[ -n "$technitium_pw" ]] || { printf 'empty value, aborting\n' >&2; exit 1; }
    printf '%s' "$technitium_pw" | sudo podman secret create technitium-admin - >/dev/null
    unset technitium_pw
    printf 'create %-11s %s\n' root technitium-admin
fi

# --- vaultwarden user: isolated PostgreSQL + SMTP --------------------------
if ! exists vaultwarden vaultwarden-postgres || ! exists vaultwarden vaultwarden-postgres-url; then
    vw_pw="$(openssl rand -hex 32)"
    create_value vaultwarden vaultwarden-postgres "$vw_pw"
    create_value vaultwarden vaultwarden-postgres-url \
        "postgresql://vaultwarden:${vw_pw}@vaultwarden-postgres:5432/vaultwarden"
    unset vw_pw
fi

printf '\nVaultwarden SMTP token (same Cloudflare token or a dedicated one): ' >&2
read -r -s vw_smtp; printf '\n' >&2
if [[ -n "$vw_smtp" ]]; then
    create_value vaultwarden vaultwarden-smtp "$vw_smtp"
    unset vw_smtp
else
    printf 'skip Vaultwarden SMTP secret\n'
fi

printf '\nDone. Verify names only:\n'
printf '  sudo -u podman podman secret ls\n'
printf '  sudo -u vaultwarden podman secret ls\n'
printf '  sudo podman secret ls\n'
