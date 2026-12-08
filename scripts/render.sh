#!/usr/bin/env bash
# 渲染 configs/ 下的模板：只替换 homelab.env 中已定义的变量。
# 用法：bash scripts/render.sh <模板路径>  （结果写到 stdout）
# 未在 homelab.env 中定义的 ${...} 会原样保留，例如 systemd 单元的运行时变量。
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "用法: $0 <模板路径>" >&2
  exit 64
fi

template="$1"
repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
env_file="${HOMELAB_ENV:-${repo_dir}/data/homelab.env}"

[ -r "$template" ] || { echo "模板不可读: $template" >&2; exit 1; }
[ -r "$env_file" ] || { echo "环境文件不可读: $env_file" >&2; exit 1; }

set -a
# shellcheck disable=SC1090
. "$env_file"
set +a

vars=
for name in $(envsubst --variables < "$template"); do
  set +u
  value="${!name}"
  set -u
  if [ -n "$value" ]; then
    vars="${vars}\${${name}} "
  fi
done

if [ -n "$vars" ]; then
  envsubst "$vars" < "$template"
else
  cat "$template"
fi
