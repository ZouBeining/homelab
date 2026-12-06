# HomeLab Deployment Documentation System

> **Project:** single-node Arch Linux home server rebuilt as a secure, observable,
> recoverable and extensible home lab.
> **Baseline:** [`docs/HANDOVER.md`](docs/HANDOVER.md) (the only confirmed
> requirements baseline) and [`docs/PROMPT.md`](docs/PROMPT.md) (the execution
> contract).
> **Existing installation:** [`docs/INSTALL.md`](docs/INSTALL.md) records the
> one-time build of this machine. **It is not a reinstall or migration script.**
> **Document status:** specification complete; **no server operation has been
> executed by this repository.** The server has not been inspected from this
> workspace, so every "To be check from server" value is still open.

---

## 0. Read this first

The target machine is **already installed**. The disk layout, filesystem UUIDs,
Btrfs subvolumes and `/sda` mount point are protected assets.

**Absolute prohibitions** (from `docs/PROMPT.md`, reproduced as a gate, not as a
suggestion):

- do not re-partition, format, or recreate any filesystem;
- do not change the Btrfs subvolume layout;
- do not change the `/sda` mount point or rename it;
- do not migrate system-critical directories to `/sda`;
- do not write application data before the mount has been verified;
- do not introduce LUKS or require re-encryption;
- do not overwrite existing user data;
- do not run any destructive command without an explicit, itemized user approval.

Any command that could match one of the items above must stop at
**"检查 → 计划 → 批准 → 实施 → 验证 → 记录"** and must never be inferred from
"the user wants this feature".

---

## 1. What this repository contains

This repository is the deployment documentation system requested by
`docs/PROMPT.md`: the architecture, the operational procedures, the acceptance
gates and the version-controlled configuration templates. It is written so that
a human operator or an AI coding agent can execute it phase by phase.

```text
.
├── README.md                     # this file: entry point, index, gates
├── docs/
│   ├── PROMPT.md                 # existing execution contract (do not edit)
│   ├── HANDOVER.md               # existing confirmed baseline (do not edit)
│   ├── INSTALL.md                # existing one-time install record (do not edit)
│   ├── architecture.md           # components, layering, data flows, naming
│   ├── storage.md                # disks, directories, ownership, container storage
│   ├── NETWORK.md                # network, DNS, Caddy, Cloudflare, Tailscale
│   ├── CONTAINER.md              # Podman, Quadlet, services, secrets, resources
│   ├── MANAGE.md                 # Ansible, Cockpit, monitoring/backup entry points
│   ├── security.md               # accounts, UID/GID, secrets, firewall, exposure
│   ├── backup-restore.md         # Restic, cold backup disk, restore runbooks
│   ├── monitoring.md             # Prometheus, Grafana, Alertmanager, exporters
│   ├── maintenance.md            # upgrades, snapshots, rollback, DB major upgrades
│   ├── troubleshooting.md        # symptom → diagnosis → fix → verify → rollback
│   ├── acceptance.md             # all hard gates with evidence fields
│   ├── deployment.md             # Phase 0-9 execution plan and approvals
│   ├── variables.md              # every unknown value, class and collection command
│   ├── conflicts.md              # contradictions found in the baseline
│   └── verification.md           # official-source verification log
├── config/                       # files referenced verbatim by docs/INSTALL.md
│   ├── etc/ssh/sshd_config.d/10-hardening.conf
│   ├── etc/sysctl.d/90-homelab.conf
│   ├── etc/systemd/journald.conf.d/10-homelab.conf
│   └── etc/systemd/logind.conf.d/10-homelab.conf
├── configs/                      # deployment configuration templates (Git managed)
│   ├── .gitignore
│   ├── env.example
│   ├── ansible/
│   ├── quadlet/                  # .network, .container, .volume sources
│   ├── caddy/
│   ├── prometheus/               # prometheus.yml + rules/*
│   ├── alertmanager/
│   ├── grafana/                  # provisioning + dashboard JSON
│   └── systemd/                  # native host units (Caddy, cloudflared, exporters, Restic)
└── scripts/                      # read-only checks, deployment, backup, acceptance
```

`docs/NETWORK.md` is the network document. `docs/INSTALL.md` links to
`NETWORK.md`, `CONTAINER.md` and `MANAGE.md`; on a case-insensitive filesystem
`docs/network.md` and `docs/NETWORK.md` are the same path. See
[`docs/conflicts.md`](docs/conflicts.md) for why this is the only safe name.
No existing document was modified.

---

## 2. Document map

| Document | Answers these questions | Read before |
|---|---|---|
| [`docs/deployment.md`](docs/deployment.md) | What do I execute, in which order, and where is the approval gate? | any action |
| [`docs/runbook.md`](docs/runbook.md) | How to read the set and run the deployment manually, step by step | before Phase 0 |
| [`docs/variables.md`](docs/variables.md) | Which values are missing and how do I obtain them safely? | Phase 0 |
| [`docs/architecture.md`](docs/architecture.md) | How do the pieces fit, what talks to what, what is the naming scheme? | design review |
| [`docs/storage.md`](docs/storage.md) | Where does each byte live, who owns it, what may never be touched? | Phase 1 |
| [`docs/NETWORK.md`](docs/NETWORK.md) | Networks, ports, DNS, split horizon, Caddy, Tunnel, Access, TLS, Tailscale | Phase 5 |
| [`docs/CONTAINER.md`](docs/CONTAINER.md) | Podman boundaries, Quadlet units, secrets, dependency and resource rules | Phase 2-4 |
| [`docs/security.md`](docs/security.md) | Identity, permissions, exposure matrix, secret custody, Podman API risk | always |
| [`docs/monitoring.md`](docs/monitoring.md) | Exporters, scrape jobs, rules, alert routing, dashboards | Phase 6 |
| [`docs/backup-restore.md`](docs/backup-restore.md) | Backup scope, cold-disk guard, consistency, restore runbooks, drills | Phase 7 |
| [`docs/maintenance.md`](docs/maintenance.md) | Upgrade, snapshot, rollback and DB major-version procedure | all changes |
| [`docs/troubleshooting.md`](docs/troubleshooting.md) | Every failure mode in the contract, with read-only first steps | incidents |
| [`docs/acceptance.md`](docs/acceptance.md) | The hard gates and the evidence required for each | Phase 9 |
| [`docs/verification.md`](docs/verification.md) | Which official sources were checked, when, for which version | before config changes |
| [`docs/conflicts.md`](docs/conflicts.md) | Where the baseline contradicts itself and what needs a user decision | before approval |
| [`docs/coverage.md`](docs/coverage.md) | Requirement-to-document traceability matrix | review |
| [`docs/MANAGE.md`](docs/MANAGE.md) | Ansible, Cockpit, Restic and dashboard entry points | Phase 8 |

---

## 3. Status vocabulary (mandatory)

Every statement in this documentation system that matters carries one of the
labels defined by `docs/PROMPT.md`:

| Label | Meaning | May be treated as fact? |
|---|---|---|
| **Confirmed** | Explicitly decided by the user in `HANDOVER.md` / `PROMPT.md` | yes, for design only |
| **To be check from server** | Must be read from the live server (read-only) | no |
| **To be provided by user** | Only the user can supply it | no |
| **To be checked from docs** | Must be re-verified against official documentation at deploy time | no |
| **Advice** | A recommendation that is **not** a confirmed decision | no |
| **Pending** | A blocker: do not continue the related phase until resolved | no |

This repository does not silently promote an **Advice** to **Confirmed**, and it
does not invent a value to make a table look complete. Missing values are
written as `${UPPER_SNAKE_CASE}` placeholders.

---

## 4. Service inventory (single source of truth)

| Service | Runtime | Owner account | Data | LAN/Tailscale | Public (Tunnel) |
|---|---|---|---|---|---|
| Vaultwarden | rootless Podman | `vaultwarden` | `/sda/appdata/vaultwarden` | yes | **no** (reserved) |
| Vaultwarden PostgreSQL | rootless Podman | `vaultwarden` | `/sda/appdata/vaultwarden/postgres` | internal only | no |
| Nextcloud | rootless Podman | `podman` | `/sda/appdata/nextcloud` + `/sda/data/nextcloud` | yes | **yes** (no Access, C1) |
| Nextcloud PostgreSQL | rootless Podman | `podman` | `/sda/appdata/postgres` | internal only | no |
| Nextcloud Valkey (`nextcloud-cache`) | rootless Podman | `podman` | `/sda/appdata/nextcloud-cache` | internal only | no |
| BentoPDF | rootless Podman | `podman` | `/sda/appdata/bentopdf` | yes | **yes, Cloudflare Access required** |
| Jellyfin | rootless Podman | `podman` | `/sda/appdata/jellyfin` + `/sda/data/jellyfin` | yes | no (reserved) |
| Paperless-ngx | rootless Podman | `podman` | `/sda/appdata/paperless-ngx` + `/sda/data/paperless-ngx` | yes | no (reserved) |
| Paperless PostgreSQL (shared instance) | rootless Podman | `podman` | `/sda/appdata/postgres` | internal only | no |
| Paperless Valkey (`paperless-cache`) | rootless Podman | `podman` | `/sda/appdata/paperless-cache` | internal only | no |
| Technitium DNS | **rootful** Podman | root | `/sda/appdata/technitium` | yes (DNS + admin via Caddy) | **no** |
| Caddy | native systemd | `network` (`caddy`) | `/var/lib/caddy`, `/etc/caddy` | 80/443 | entry point only |
| cloudflared | native systemd | `network` (`cloudflared`) | `/etc/cloudflared` | outbound only | tunnel endpoint |
| Prometheus | rootless Podman | `podman` | `/sda/appdata/prometheus` | internal only | no |
| Grafana | rootless Podman | `podman` | `/sda/appdata/grafana` | yes (via Caddy) | no |
| Alertmanager | rootless Podman | `podman` | `/sda/appdata/alertmanager` | internal only | no |
| ntfy | rootless Podman, **disabled** | `podman` | `/sda/appdata/ntfy` | reserved | no |
| Cockpit | native systemd | root | system | yes | **never** |
| Restic | native systemd timer | root (see `security.md` §4) | cold disk only | n/a | no |
| Exporters | native systemd | dedicated system users | n/a | `${LAN_SERVER_IP}`, firewalled to `${MONITORING_SUBNET}` | no |
| Ansible | native CLI | `admin` | repo | n/a | no |

The exact container images, tags and versions are recorded in
[`docs/CONTAINER.md`](docs/CONTAINER.md#3-image-and-version-policy) and must be
verified at deploy time (see `docs/verification.md`).

---

## 5. Public exposure matrix (hard gate)

| Hostname | Tunnel published | Cloudflare Access | Notes |
|---|---|---|---|
| `vaultwarden.${DOMAIN}` | **no** | n/a | LAN/Tailscale only; no future enablement without a new approval |
| `nextcloud.${DOMAIN}` | **yes** | **not used** | C1 decision: published without Access; brute-force and upload tests required |
| `bentopdf.${DOMAIN}` | **yes** | **required** | unauthenticated access must be impossible |
| `jellyfin.${DOMAIN}` | **no** | n/a | reserved for future |
| `paperless.${DOMAIN}` | **no** | n/a | reserved for future |
| `grafana.${DOMAIN}` | **no** | n/a | LAN/Tailscale only |
| `prometheus.${DOMAIN}` | **no** | n/a | not exposed through Caddy |
| `alertmanager.${DOMAIN}` | **no** | n/a | not exposed through Caddy |
| `technitium.${DOMAIN}` | **no** | n/a | admin via Caddy, LAN/Tailscale only |
| `cockpit.${DOMAIN}` | **no** | n/a | Cockpit must **never** be public |
| `ntfy.${DOMAIN}` | **no** | n/a | not deployed initially |

Cloudflare Access protects only traffic that traverses Cloudflare. LAN and
Tailscale clients reach Caddy directly and therefore bypass Access by design.
See [`docs/NETWORK.md`](docs/NETWORK.md#7-cloudflare-access).

---

## 6. Fast path (with approval gates)

1. **Phase 0 — read-only inspection.** Run `scripts/preflight.sh`; fill
   `docs/variables.md` with observed values. Nothing is modified.
2. **Resolve remaining inputs.** C1/C2/C3/C6/C8/C12 are decided (see
   [`docs/conflicts.md`](docs/conflicts.md) §3). Fill the still-open
   `${...}` variables and create secrets; phases touching an open variable stay
   **Pending**.
3. **Phase 1 — accounts and directories.** Apply the identity and ownership
   model; verify with `id`, `findmnt`, `stat`.
4. **Phase 2 — Podman/Quadlet foundation.** Networks, storage, secrets, logging,
   resource limits.
5. **Phase 3 — PostgreSQL and Valkey.** One shared `podman`-owned PostgreSQL
   plus one isolated Vaultwarden PostgreSQL; two independent Valkey instances.
6. **Phase 4 — applications, one at a time** (Vaultwarden, Nextcloud, BentoPDF,
   Jellyfin, Paperless-ngx, Technitium). Each has its own acceptance gate; never
   batch-start and debug later.
7. **Phase 5 — Caddy, Cloudflare, Tailscale, DNS.** Public paths, split
   horizon and TLS.
8. **Phase 6 — monitoring and alerting.** Exporters, rules, notification
   delivery tests.
9. **Phase 7 — Restic.** Cold-disk UUID guard, consistency, restore drill.
10. **Phase 8 — automation and runbooks.**
11. **Phase 9 — end-to-end acceptance.** Only after every service passed its own
    gate.

The detailed stop/go criteria are in
[`docs/deployment.md`](docs/deployment.md). Acceptance evidence is recorded in
[`docs/acceptance.md`](docs/acceptance.md).

---

## 7. Naming rules (summary)

| Object | Rule | Example |
|---|---|---|
| Linux accounts | fixed, from `variables.md` | `podman`, `vaultwarden`, `network` |
| Containers/units | service name only | `nextcloud.service` |
| Quadlet files | `<unit>.container` under the owner's `containers/systemd/` | `nextcloud.container` |
| Networks | `<role>-network` | `backend-network` |
| Volumes | `<service>-<purpose>` (only if a named volume is justified) | `grafana-data` |
| Secrets | `<service>-<purpose>`, never `-password`; PostgreSQL names contain `postgres` | `nextcloud-postgres`, `nextcloud-valkey` |
| Directories | `appdata` (never `apps`), per-service subdirectory | `/sda/appdata/nextcloud` |
| Domains | one official domain per app, everywhere | `nextcloud.${DOMAIN}` |
| Keys | `HOMELAB_*` only if not covered by a vendor variable | `HOMELAB_ROOT` |

Full tables: [`docs/architecture.md`](docs/architecture.md#6-naming-conventions),
[`docs/security.md`](docs/security.md#3-identity-and-permission-model).

---

## 8. Out of scope / forbidden by the baseline

- Kubernetes, HA clustering, an orchestrator;
- office suite (Collabora/OnlyOffice);
- Jellyfin hardware transcoding and GPU passthrough (initial phase);
- Tika and Gotenberg enabled by default;
- ntfy enabled by default;
- DHCP takeover by Technitium (the router keeps DHCP);
- LUKS/disk encryption changes;
- KeePassXC or any change to the user's hand-written credential custody;
- separate DNS names per access path (LAN/Tailscale/public must share one name);
- publishing PostgreSQL, Valkey, Podman API, Prometheus, Grafana, Technitium,
  Cockpit or Vaultwarden to the Internet.

---

## 9. Known open items

| ID | Item | Status |
|---|---|---|
| C1 | Nextcloud public publishing | **Resolved 2026-12-06**: published through Tunnel, no Access |
| C2 | `network` account model | **Resolved 2026-12-06**: single `network` account |
| C3 | BentoPDF image/port | **Resolved 2026-12-06**: `bentopdf/bentopdf-simple`, port 8080; verify the Docker Hub namespace at pull |
| C4 | Production image tags for all pinned services | **To be checked from docs** at deploy |
| C5 | `docs/network.md` vs `docs/NETWORK.md`; `config/` vs `configs/` | **Resolved by naming map**, no existing file changed |
| C6 | PostgreSQL major version | **Resolved 2026-12-06**: PostgreSQL 18 (tag pinned at deploy) |
| C7 | All `${...}` values | **To be check from server / provided by user** |
| C8 | Monitoring container networking | **Resolved 2026-12-06**: `monitoring-network`, subnet `10.89.0.0/24` |
| C12 | Tunnel origin verification | **Resolved 2026-12-06**: HTTPS origin + origin server name |
| — | podman-exporter permission model | **Pending**: enable only with restricted socket or documented alternative |

See [`docs/conflicts.md`](docs/conflicts.md) for evidence and impact.

---

## 10. Documentation maintenance

- Configuration templates in `configs/` are the version-controlled source; the
  live copies are deployed to the paths named in each file header.
- Every change to a template requires: `scripts/secret-scan.sh`, a snapshot or
  backup, a staged deploy on one service, verification, and a rollback note.
- `docs/verification.md` must be updated whenever an upstream version changes
  the conclusion recorded there.
- Files in `docs/`, `config/` and `configs/` never contain real secrets.
