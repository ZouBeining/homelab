#!/bin/sh
# Generate a runtime Valkey config from a Podman secret, then exec valkey-server.
# The password never appears in the process arguments (only in /tmp/valkey.conf,
# inside the container's private filesystem). Mounted read-only by the unit.
set -eu

if [ -z "$VALKEY_SECRET" ]; then
    echo "VALKEY_SECRET is not set" >&2
    exit 1
fi
if [ -z "$VALKEY_MAXMEMORY" ]; then
    VALKEY_MAXMEMORY=96mb
fi

conf=/tmp/valkey.conf
umask 077
{
    echo "bind 0.0.0.0"
    echo "protected-mode yes"
    echo "port 6379"
    echo "maxmemory $VALKEY_MAXMEMORY"
    echo "maxmemory-policy allkeys-lru"
    echo "appendonly no"
    echo 'save ""'
    printf 'requirepass %s\n' "$(cat "/run/secrets/$VALKEY_SECRET")"
} > "$conf"

exec valkey-server "$conf"
