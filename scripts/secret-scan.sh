#!/usr/bin/env bash
# scripts/secret-scan.sh
# Fail on high-confidence secret material in the working tree, the staged
# changes, or (with --history) the whole Git history.
#
# Usage:
#   ./scripts/secret-scan.sh              # tracked working tree
#   ./scripts/secret-scan.sh --staged     # staged diff only
#   ./scripts/secret-scan.sh --history    # full git history (slow)
#   ./scripts/secret-scan.sh --stdin      # scan stdin
#
# This is a safety net, not a proof. A human review of `git diff` is still required.

set -Eeuo pipefail

PATTERN="-----BEGIN [A-Z ]*PRIVATE KEY-----|(ghp_|github_pat_|gho_|ghu_|ghs_|ghr_)[A-Za-z0-9_]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{35}|sk-[A-Za-z0-9]{20,}|eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}\.|(password|passwd|secret|token|api_key|apikey)[[:space:]]*[:=][[:space:]]*[\"'][^\"'\$<{][^\"']{7,}[\"']"

redact() {
    # Keep the line but hide most of a long match.
    sed -E 's/(.{0,120}).*/\1 [...]/'
}

scan_text() {
    local label="$1"
    local findings=0 line
    while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        findings=1
        printf 'FINDING [%s] %s\n' "$label" "$(printf '%s' "$line" | redact)"
    done < <(grep -nE -- "$PATTERN" || true)
    return "$findings"
}

mode="tree"
for arg in "$@"; do
    case "$arg" in
        --staged)  mode="staged" ;;
        --history) mode="history" ;;
        --stdin)   mode="stdin" ;;
        -h|--help) sed -n '1,20p' "$0"; exit 0 ;;
        *) printf 'unknown argument: %s\n' "$arg" >&2; exit 2 ;;
    esac
done

case "$mode" in
    stdin)
        scan_text "stdin" || exit 1
        ;;
    staged)
        scan_text "staged" < <(git diff --cached -U0 || true) || exit 1
        ;;
    history)
        scan_text "history" < <(git log --all -p --no-color || true) || exit 1
        ;;
    tree)
        git ls-files --cached --others --exclude-standard -z | while IFS= read -r -d '' file; do
            [ -f "$file" ] || continue
            grep -nE -- "$PATTERN" -- "$file" || true
        done | scan_text "tree" || exit 1
        ;;
esac

printf 'secret-scan: no high-confidence secrets found (%s)\n' "$mode"
