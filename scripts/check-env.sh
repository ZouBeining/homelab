#!/usr/bin/env bash
# 校验 ${REPO_DIR}/data/homelab.env：未解析/空值、凭据键、文件权限。
# 用法：bash scripts/check-env.sh
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
env_file="${HOMELAB_ENV:-${repo_dir}/data/homelab.env}"

[ -r "$env_file" ] || { echo "环境文件不可读: $env_file" >&2; exit 1; }

fail=0
if grep -niE '^[A-Za-z0-9_]*(TOKEN|PASSWORD|SECRET|PASSPHRASE|API_KEY)[A-Za-z0-9_]*=' "$env_file"; then
  echo "凭据键不能出现在 homelab.env" >&2
  fail=1
fi

set -a
# shellcheck disable=SC1090
. "$env_file"
set +a

for name in $(grep -oE '^[A-Za-z_][A-Za-z0-9_]*=' "$env_file" | tr -d '='); do
  case "$name" in
    http_proxy|https_proxy|no_proxy) continue ;;
  esac
  set +u
  value="${!name}"
  set -u
  if [ -z "$value" ]; then
    echo "空值或未解析: $name"
    fail=1
  fi
done

mode=$(stat -c '%U:%G %a' "$env_file")
if [ "$mode" != "root:root 640" ]; then
  echo "权限应为 root:root 640，实际为 $mode"
  fail=1
fi

if [ "$fail" -ne 0 ]; then
  echo "homelab.env 校验失败" >&2
  exit 1
fi
echo "homelab.env 校验通过"
