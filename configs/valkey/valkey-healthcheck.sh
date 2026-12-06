#!/bin/sh
# Healthcheck: authenticate with the mounted secret and expect PONG.
# Usage: valkey-healthcheck.sh <secret-name>
set -eu
[ -n "${1:-}" ] || { echo "secret name required" >&2; exit 2; }
exec valkey-cli --no-auth-warning -a "$(cat "/run/secrets/$1")" ping | grep -q PONG
