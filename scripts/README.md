# scripts/

Operational scripts for the documentation system. They are deliberately small,
readable, and fail closed. Run them from the repository root unless stated.

| Script | Changes state? | Purpose |
|---|---|---|
| `preflight.sh` | **no** | Phase 0 read-only inventory |
| `render-configs.sh` | writes only to `--out` | render `${VAR}` templates from the non-secret env file |
| `create-secrets.sh` | creates Podman secrets | prompt/generate secrets in the correct per-user store; never prints values |
| `firewall.sh` | **yes** (firewalld) | apply the LAN/Tailscale zones; `--dry-run` supported |
| `backup.sh` | **yes** (cold disk + repository) | guarded Restic backup with DB dumps and metrics |
| `restore-drill.sh` | writes only to `/sda/restore-drill` | safe restore drill |
| `secret-scan.sh` | **no** | scan working tree/staged/history for secret material |
| `acceptance.sh` | **no** | mechanical evidence check |

## Safety rules

- `backup.sh` and `restore-drill.sh` must run as **root**; everything else as
  `admin` (they use `sudo` where needed).
- No script accepts a password as an argument.
- `firewall.sh` and any command that changes reachability is approval-gated
  (`docs/deployment.md` §1).
- `render-configs.sh` does not install anything; review the output and deploy it
  through `configs/ansible` or the documented copy commands.
- `secret-scan.sh` is a net, not a proof; review `git diff --cached` by hand.
- On a fresh clone, mark the scripts executable once:
  `chmod +x scripts/*.sh scripts/lib/guards.sh`.

## Typical order

```bash
./scripts/preflight.sh
./scripts/render-configs.sh --env /sda/appdata/homelab.env --out /sda/appdata/render --strict
sudo ./scripts/create-secrets.sh
sudo ./scripts/firewall.sh --dry-run
sudo ./scripts/backup.sh
sudo ./scripts/restore-drill.sh --path /sda/appdata/grafana
./scripts/secret-scan.sh
./scripts/acceptance.sh
```
