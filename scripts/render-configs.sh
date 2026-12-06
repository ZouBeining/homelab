#!/usr/bin/env bash
# scripts/render-configs.sh
# Render ${UPPER_SNAKE_CASE} placeholders in the config templates using the
# non-secret environment file. Writes to an output tree; never installs itself.
#
# Usage:
#   scripts/render-configs.sh --env /sda/appdata/homelab.env --out /tmp/render
#   scripts/render-configs.sh --env ... --out ... --strict
#
# The output still contains no secrets; secrets are separate Podman secrets.

set -Eeuo pipefail

ENV_FILE="/sda/appdata/homelab.env"
OUT_DIR=""
STRICT=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --env) ENV_FILE="${2:?}"; shift 2 ;;
        --out) OUT_DIR="${2:?}"; shift 2 ;;
        --strict) STRICT=1; shift ;;
        -h|--help) sed -n '1,18p' "$0"; exit 0 ;;
        *) printf 'unknown argument: %s\n' "$1" >&2; exit 2 ;;
    esac
done

[[ -r "$ENV_FILE" ]] || { printf 'cannot read env file: %s\n' "$ENV_FILE" >&2; exit 1; }
[[ -n "$OUT_DIR" ]] || { printf '--out is required\n' >&2; exit 1; }

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p -- "$OUT_DIR"

# Load only assignments; do not execute the file.
declare -A VARS=()
while IFS='=' read -r key value; do
    [[ "$key" =~ ^[A-Z][A-Z0-9_]*$ ]] || continue
    value="${value%$'\r'}"
    VARS["$key"]="$value"
done < <(grep -E '^[A-Z][A-Z0-9_]*=' "$ENV_FILE" || true)

escape_replacement() {
    printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'
}

render_file() {
    local src="$1" dst="$2" key value missing=0
    mkdir -p -- "$(dirname -- "$dst")"
    cp -- "$src" "$dst"
    for key in "${!VARS[@]}"; do
        value="$(escape_replacement "${VARS[$key]}")"
        sed -i "s|\\\${${key}}|${value}|g" "$dst"
    done

    # Report leftovers; the Caddyfile uses {$VAR} syntax and is intentionally
    # resolved by Caddy itself, not here.
    if grep -nE '\$\{[A-Z][A-Z0-9_]*\}' "$dst" >/dev/null 2>&1; then
        printf 'UNRESOLVED in %s:\n' "$dst" >&2
        grep -nE '\$\{[A-Z][A-Z0-9_]*\}' "$dst" >&2 || true
        missing=1
    fi
    return "$missing"
}

failed=0
while IFS= read -r -d '' src; do
    rel="${src#"$repo_root/configs/"}"
    dst="$OUT_DIR/$rel"
    if ! render_file "$src" "$dst"; then
        failed=1
    fi
done < <(find "$repo_root/configs" -type f \
    ! -name '.gitignore' ! -name '*.example' ! -name '*.md' ! -name '*.disabled' -print0)

printf 'Rendered configs into %s\n' "$OUT_DIR"
if (( failed )); then
    printf 'Some files still contain ${...} placeholders. Fill the env file first.\n' >&2
    (( STRICT )) && exit 1
fi
exit 0
