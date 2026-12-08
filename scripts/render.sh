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

# 1) 收集 env 文件里声明过的变量名（不执行 envsubst --variables）
declare -A env_set=()
while IFS= read -r line; do
  if [[ $line =~ ^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*= ]]; then
    env_set["${BASH_REMATCH[2]}"]=1
  fi
done < "$env_file"

# 2) 载入 env 文件
set -a
# shellcheck disable=SC1090
. "$env_file"
set +a

# 3) 从模板中提取 ${VAR} / $VAR 并去重
mapfile -t candidates < <(
  grep -oE '\$\{[A-Za-z_][A-Za-z0-9_]*\}|\$[A-Za-z_][A-Za-z0-9_]*' "$template" \
    | sed -E 's/^\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?$/\1/' \
    | sort -u
) || true

# 4) 构造 envsubst 的 SHELL-FORMAT（只包含 env 文件中定义且非空的变量）
fmt=""
for name in "${candidates[@]}"; do
  [ -n "${env_set[$name]:-}" ] || continue   # 必须出现在 env 文件里
  [ -v "$name" ] || continue                 # 防御：变量存在
  [ -n "${!name}" ] || continue              # 值为空也跳过（保持原脚本行为）
  fmt+="\${${name}}"
done

# 5) 渲染
if [ -n "$fmt" ]; then
  envsubst "$fmt" < "$template"
else
  cat "$template"
fi
