# Requirements Coverage Matrix

> Maps the mandatory topics in `docs/PROMPT.md` / `docs/HANDOVER.md` to the
> document and configuration that satisfy them. A row is **covered** only when
> the document contains an executable procedure or gate, not just a statement.

| Requirement area | Document | Configuration / procedure | Status |
|---|---|---|---|
| Project background, hardware, existing system | `README.md`, `architecture.md` | — | covered |
| Non-destructive disk constraints | `storage.md` §1, `deployment.md` §1 | `scripts/lib/guards.sh` | covered |
| Disk layout, UUID validation, mount point | `storage.md` §1-§2 | `preflight.sh`, `guards.sh` | covered |
| `appdata` vs data vs images separation | `storage.md` §2 | Quadlet bind mounts | covered |
| Btrfs, Snapper, snap-pac, grub-btrfs, rollback | `maintenance.md` §2-§3 | `config` + INSTALL baseline | covered (host state: To be check from server) |
| Rootless/rootful Podman boundaries | `CONTAINER.md` §1, `security.md` §2 | Quadlet owners/dirs | covered |
| Quadlet files and type applicability | `CONTAINER.md` §4 | `configs/quadlet/` | covered |
| `Wants`/`Requires`/`After` semantics | `architecture.md` §8 | unit templates | covered |
| Unit `Description=` convention | `CONTAINER.md` §4.3 | all `.container` | covered |
| Image source and version policy | `CONTAINER.md` §3, `verification.md` | `configs/env.example` | covered; tags Pending (C4) |
| Networks and isolation | `NETWORK.md` §2 | `.network` units | covered |
| Port publishing rules | `NETWORK.md` §2.1, `architecture.md` §7 | Quadlet `PublishPort` | covered |
| Monitoring network and exporter access | `NETWORK.md` §8, `monitoring.md` §2 | `monitoring-network`, `homelab-monitoring` firewall zone | covered (C8) |
| Podman API and exporter risk | `security.md` §5.4, `monitoring.md` §2 | `podman-exporter.service` (not enabled) | Pending (separate decision) |
| Caddy native + TLS + real IP + limits | `NETWORK.md` §5, §9 | `configs/caddy/`, `caddy.service` | covered |
| Cloudflare Tunnel (remote-managed) | `NETWORK.md` §6 | `cloudflared.service`, Dashboard steps | covered |
| Cloudflare Access (BentoPDF only) | `NETWORK.md` §7 | Dashboard steps | covered |
| Unified domain on LAN/Tailscale/public | `NETWORK.md` §4, §11 | Caddy site policy | covered |
| Public exposure matrix | `README.md` §5, `NETWORK.md` §12 | Tunnel routes + Caddy | covered; C1 published |
| Cloudflare upload limits / Nextcloud tests | `NETWORK.md` §10 | test matrix | covered |
| Technitium rootful, split horizon, no DHCP | `NETWORK.md` §4, `CONTAINER.md` §7.6 | `technitium.container` | covered |
| Host split DNS, no forwarding loop | `NETWORK.md` §4.3-§4.4 | `configs/network/` | covered |
| Tailscale split DNS/ACL | `NETWORK.md` §11 | console steps | covered |
| Vaultwarden isolation and no admin token | `CONTAINER.md` §7.1, `security.md` §6.1 | `vaultwarden*` units | covered |
| Nextcloud PG/Valkey/trusted proxies | `CONTAINER.md` §7.2 | `nextcloud.container` | covered |
| BentoPDF public + Access + limits | `CONTAINER.md` §7.3 | `bentopdf.container` | covered; namespace confirm (U1) |
| Jellyfin direct play, no GPU | `CONTAINER.md` §7.4, `maintenance.md` §7.3 | `jellyfin.container` | covered |
| Paperless PG/Valkey/OCR/Tika/Gotenberg | `CONTAINER.md` §7.5, `maintenance.md` §7.1 | `paperless-ngx.container` | covered; OCR pack U3 |
| Shared + isolated PostgreSQL, roles | `CONTAINER.md` §5 | `postgres.container`, `provision.sql` | covered; PostgreSQL 18 (C6) |
| Two Valkey instances, auth | `CONTAINER.md` §6 | cache units + scripts | covered |
| Secret naming, generation, custody | `security.md` §4 | `create-secrets.sh` | covered |
| Email (Cloudflare preferred + Outlook fallback) | `monitoring.md` §8 | `alertmanager.yml`, app env | covered |
| Telegram + alert levels/routing/inhibition | `monitoring.md` §5 | `alertmanager.yml` | covered |
| ntfy kept disabled with full runbook | `monitoring.md` §9 | `ntfy.container` (no `[Install]`) | covered |
| Prometheus/Grafana/Alertmanager/exporters | `monitoring.md` §2-§6 | `configs/prometheus/`, units | covered |
| Rule file split, no `-alerts` suffix | `monitoring.md` §3.1 | `configs/prometheus/rules/` | covered |
| Dashboards with dependencies | `monitoring.md` §6 | `configs/grafana/` | covered |
| Restic, cold disk, UUID guard, no fallback | `backup-restore.md` §1, §5 | `backup.sh`, `guards.sh` | covered |
| Consistent DB backup | `backup-restore.md` §4 | `pg_dump` in `backup.sh` | covered |
| Restore runbooks + monthly drill | `backup-restore.md` §8-§9 | `restore-drill.sh` | covered |
| Disaster scenarios incl. lost password | `backup-restore.md` §8 | runbooks | covered |
| Ansible structure and idempotence | `MANAGE.md` §1, `configs/ansible/` | playbooks/roles | covered |
| Git hygiene and secret scanning | `security.md` §7 | `configs/.gitignore`, `secret-scan.sh` | covered |
| Accounts, UID/GID, subuid, permissions | `security.md` §2-§3, `storage.md` §3 | account/directory procedures | covered; values open |
| Resource limits (8 GB) | `CONTAINER.md` §9, `architecture.md` §10 | unit limits + Prometheus retention | covered; measure at deploy |
| Phased deployment and approvals | `deployment.md` | gates G0-G9 | covered |
| Acceptance gates | `acceptance.md` | evidence fields | covered; not run |
| Upgrade, rollback, DB major upgrade | `maintenance.md` §3-§6 | procedures | covered |
| Troubleshooting all listed failure modes | `troubleshooting.md` | per-service sections | covered |
| Official-source verification | `verification.md` | dated table + open items | covered |
| Conflicts and decisions | `conflicts.md` | C1-C15 | covered / some Pending |
| Unknown variables and classification | `variables.md` | 5 classes + commands | covered |

## Hard gates that cannot be "documented only"

These require a live execution and are therefore **not claimed as done**:

- `docs/acceptance.md` §2-§10;
- every real email/Telegram test;
- Cloudflare Access tests;
- cold-disk unmounted failure test;
- restore drill;
- measured resource usage.
