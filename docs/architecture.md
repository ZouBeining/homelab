# Architecture

> **Status:** design specification derived from `docs/HANDOVER.md` and
> `docs/PROMPT.md`. Nothing in this document is a record of an executed change.
> Values written `${LIKE_THIS}` are unresolved; see `docs/variables.md`.
> **Scope:** the single existing Arch Linux node and its future extension path.

---

## 1. Goals and non-goals

### 1.1 Goals (confirmed)

- Keep the **existing** Arch Linux installation, LTS kernel, Btrfs layout and
  `/sda` data disk intact.
- Separate runtime responsibilities by account: one admin, one ordinary
  rootless container owner, one isolated Vaultwarden owner, one network service
  owner, and one explicitly approved rootful container (Technitium).
- Run every container under systemd through Quadlet, with explicit ordering,
  dependency, health and restart semantics.
- Provide one official HTTPS hostname per application on LAN, Tailscale and
  the Internet, with different DNS resolution paths only.
- Monitor the host, containers, databases, DNS, proxy, tunnel, backups and
  certificates; alert by email and Telegram; keep ntfy as a disabled reserve.
- Back up configuration, appdata, user data and consistent database dumps to an
  encrypted Restic repository on a **cold, UUID-verified** external disk.
- Make every phase verifiable, reversible and repeatable through Ansible.

### 1.2 Non-goals (explicitly out of scope)

Kubernetes; high availability; office suite; hardware transcoding/GPU
passthrough; TLS interception; DHCP takeover; LUKS introduction; a second
management node (only prepared for); WAF or IDS; a public Vaultwarden.

---

## 2. Runtime boundaries

```text
+----------------------------------------------------------------------------------+
| Physical host (Arch Linux, linux-lts, systemd, NetworkManager, firewalld, GRUB)  |
|                                                                                  |
|  Native host services                  Rootless Podman (user "podman")           |
|  ---------------------                 --------------------------------           |
|  Caddy            :80/:443             backend-network                            |
|  cloudflared      outbound             +-- postgres (shared)                     |
|  node_exporter    :9100 lo             +-- nextcloud-cache (valkey)            |
|  blackbox_exporter:9115 lo             +-- paperless-cache (valkey)              |
|  systemd_exporter :9558 lo             +-- nextcloud                         |
|  smartctl_exporter:9633 lo             +-- paperless-ngx                         |
|  podman_exporter  :9882 lo             +-- jellyfin                              |
|  postgres_exporter:9187 lo             +-- bentopdf                              |
|  Cockpit          :9090                +-- prometheus, grafana, alertmanager     |
|  Restic (timer)                        |   (monitoring-network; loopback-published UIs) |
|  Ansible (admin)                       +-- ntfy (disabled)                        |
|                                                                                  |
|  Every application port is published on 127.0.0.1 and reached only by Caddy.     |
|  No application is attached to ingress-network (reserved, no members).           |
|                                                                                  |
|  Rootless Podman (user "vaultwarden")  Rootful Podman (root)                     |
|  ------------------------------------  -----------------------------------       |
|  vaultwarden-network                    technitium (DNS :53, admin :5380)        |
|  +-- vaultwarden-postgres                                                       |
|  +-- vaultwarden                                                                |
+----------------------------------------------------------------------------------+
```

Six trust boundaries are intentional:

1. **`admin`** administers the system and Ansible, never a normal container.
2. **`podman`** owns ordinary rootless containers *and* its own image store.
3. **`vaultwarden`** owns an independent image store, network, PostgreSQL,
   secrets and appdata. It shares nothing with `podman`.
4. **root** runs rootful Technitium only; this exception is recorded and
   justified (port 53 / DAC).
5. **`network`** owns the native edge (Caddy, cloudflared) and therefore the
   only listeners on 80/443.
6. **Exporter accounts** are unprivileged, listen on `${LAN_SERVER_IP}` with
   firewalld restricted to `${MONITORING_SUBNET}`, and are granted the narrowest
   kernel/D-Bus access each exporter needs.

The **host is not a container DNS client**: it uses external resolvers by
default and routes only the internal domains to Technitium through
systemd-resolved split DNS. See `NETWORK.md` §4.

---

## 3. Layering and dependency direction

| Layer | Members | May depend on | Must never depend on |
|---|---|---|---|
| L0 Physical/storage | `/`, `/sda`, Btrfs, ext4, snapshots | — | application state |
| L1 Host services | systemd, NetworkManager, firewalld, Cockpit, SSH, Snapper, time sync | L0 | containers |
| L2 Container runtime | Podman, Quadlet generator, user managers, networks, secret stores | L1 | application images |
| L3 Data services | shared PostgreSQL, Vaultwarden PostgreSQL, two Valkey instances | L2 | application containers |
| L4 Applications | Vaultwarden, Nextcloud, BentoPDF, Jellyfin, Paperless-ngx, Technitium | L3 (if any), L2 | the internet |
| L5 Edge | Caddy, cloudflared, Tailscale, Technitium | L1, L4 (localhost only) | container internals |
| L6 Observability | exporters, Prometheus, Alertmanager, Grafana | L1-L5 (read-only) | write access to applications |
| L7 Protection | Restic, snapshot policy, restore drills | L0-L6 (read-only) | modifying production |

Dependencies point **downward only**. An application may read its own data and
talk to its own database/cache; it never talks to another application's
database or appdata. Prometheus may scrape; it never writes. Restic reads
everything it backs up and writes only to the cold disk.

---

## 4. Component responsibilities

| Component | Responsibility | Explicitly not responsible for |
|---|---|---|
| `admin` + Ansible | host packages, users, firewall, units, verification | running Vaultwarden/Nextcloud workloads |
| `podman` user | ordinary rootless containers, its image store, shared PostgreSQL, caches, monitoring containers | Vaultwarden, DNS, 80/443 |
| `vaultwarden` user | isolated Vaultwarden + its PostgreSQL | anything else |
| root + Technitium | authoritative DNS for internal zones, split-horizon records | DHCP, recursion for the host |
| `network` + Caddy | TLS termination, reverse proxy, header/real-IP handling, rate limits | application authentication |
| `network` + cloudflared | outbound Tunnel to Cloudflare, `→ Caddy → service` only | direct access to containers |
| Prometheus | scrape, retain, evaluate rules, route alerts | remediation |
| Alertmanager | deduplicate, group, inhibit, notify (email, Telegram) | collecting metrics |
| Grafana | visualization via Prometheus | public exposure, alerting source of truth |
| Restic | encrypted, deduplicated backup to cold disk | being the only copy of anything |
| Snapper | local system/config snapshots for rollback | data backup, automatic rollback |

---

## 5. Data flows

### 5.1 LAN HTTPS

```text
client → Technitium (override: app.${DOMAIN} → ${LAN_SERVER_IP})
       → Caddy :443 (${LAN_SERVER_IP}) → 127.0.0.1:${APP_PORT} → container
```

### 5.2 Tailscale HTTPS

```text
client → Tailscale Split DNS (app.${DOMAIN} → Technitium)
       → Technitium → ${TAILSCALE_SERVER_IP}
       → Caddy :443 (${TAILSCALE_SERVER_IP}) → 127.0.0.1:${APP_PORT} → container
```

### 5.3 Public HTTPS (only the services in the exposure matrix)

```text
Internet → Cloudflare edge TLS → Remote-managed Tunnel (outbound)
        → cloudflared → https://127.0.0.1:443 (SNI = app.${DOMAIN})
        → Caddy → 127.0.0.1:${APP_PORT} → container
```

The Tunnel never points at a container port. There is no inbound port forward
on the router. The only listener reachable from the Tunnel is Caddy.

### 5.4 Internal service traffic

```text
nextcloud ──backend-network──▶ postgres:5432 / nextcloud-cache:6379
paperless-ngx ──backend-network──▶ postgres:5432 / paperless-cache:6379
vaultwarden ──vaultwarden-network──▶ vaultwarden-postgres:5432
```

No database or cache publishes a host port. No application may reach another
application's database network.

### 5.5 Observability

```text
exporters (${LAN_SERVER_IP}, firewalled) ◀── Prometheus ──▶ rules
Prometheus ──▶ Alertmanager ──▶ SMTP / Telegram
Grafana ──▶ Prometheus (monitoring-network)
```

### 5.6 Backup

```text
/etc + /sda/appdata + /sda/data + DB dumps ──▶ Restic ──▶ ${COLD_BACKUP_MOUNTPOINT}
```

The cold disk guard verifies UUID, mount point, filesystem and free space
**before** Restic runs. See `backup-restore.md`.

---

## 6. Naming conventions

All identifiers are lowercase ASCII, hyphen-separated, and derived from the
service key. A service key never changes once deployed.

| Artifact | Pattern | Examples |
|---|---|---|
| Service key | `<name>` | `vaultwarden`, `nextcloud`, `bentopdf`, `jellyfin`, `paperless-ngx`, `technitium`, `postgres`, `nextcloud-cache`, `paperless-cache`, `prometheus`, `grafana`, `alertmanager`, `ntfy` |
| Quadlet unit | `<unit>.container` → `<unit>.service` | `paperless-ngx.container` → `paperless-ngx.service` |
| Rootless unit directory | `~<owner>/.config/containers/systemd/` | `/home/podman/.config/containers/systemd/` |
| Rootful unit directory | `/etc/containers/systemd/` | `/etc/containers/systemd/technitium.container` |
| Podman network | `backend-network`, `monitoring-network`, `ingress-network`, `vaultwarden-network` | |
| Host published port | `127.0.0.1:18xxx` | `18082` (Nextcloud) |
| Secret | `<service>-<purpose>`; no `-password`; PostgreSQL names contain `postgres` | `nextcloud-postgres`, `paperless-ngx-valkey`, `vaultwarden-postgres`, `cloudflare-tunnel` |
| Database | `<app>` | `nextcloud`, `paperless`, `vaultwarden` |
| Database role | `<app>` | `nextcloud`, `paperless`, `vaultwarden` |
| appdata | `/sda/appdata/<service>` | `/sda/appdata/nextcloud` |
| user data | `/sda/data/<service>` | `/sda/data/jellyfin` |
| Hostname | `<app>.${DOMAIN}` | `nextcloud.${DOMAIN}` |
| Native unit | `<service>.service` | `caddy.service`, `cloudflared.service` |
| Backup artifact | `restic-<scope>.service` / `.timer` | `restic-backup.service` |
| Restic snapshot tag | `<scope>/<app>` | `appdata/nextcloud`, `db/nextcloud` |
| Alert rule file | `<domain>.yml` (no `-alerts` suffix) | `rules/storage.yml`, `rules/database.yml` |

Forbidden names: `apps` (must be `appdata`), `nextcloud_db` style underscore
databases (use the service key), `*-password` secrets, per-path hostnames such
as `nextcloud.lan`, `nextcloud.tailnet`, `nextcloud-public.${DOMAIN}`.

---

## 7. Port map

### 7.1 Host listeners

| Port | Bind | Owner | Purpose | Reachable from |
|---:|---|---|---|---|
| 22/tcp | all | root | SSH, key-only | LAN/Tailscale (firewalld) |
| 53/udp+tcp | `${LAN_SERVER_IP}` | root/Technitium | LAN DNS | LAN |
| 53/udp+tcp | `${TAILSCALE_SERVER_IP}` | root/Technitium | Tailscale DNS | tailnet |
| 80/tcp | all | Caddy | ACME/redirect | LAN/Tailscale |
| 443/tcp | all | Caddy | HTTPS entry | LAN/Tailscale/Tunnel |
| 9090/tcp | all | Cockpit | admin UI | LAN/Tailscale only |
| 13000/tcp | 127.0.0.1 | Grafana | Caddy upstream | Caddy |
| 15380/tcp | 127.0.0.1 | rootful Technitium | admin UI via Caddy | Caddy |
| 18000/tcp | 127.0.0.1 | Paperless-ngx | Caddy upstream | Caddy |
| 18081/tcp | 127.0.0.1 | Vaultwarden | Caddy upstream | Caddy |
| 18082/tcp | 127.0.0.1 | Nextcloud | Caddy upstream | Caddy |
| 18083/tcp | 127.0.0.1 | BentoPDF | Caddy upstream | Caddy |
| 18085/tcp | 127.0.0.1 | ntfy (disabled) | future | local only |
| 18096/tcp | 127.0.0.1 | Jellyfin | Caddy upstream | Caddy |
| 19090/tcp | 127.0.0.1 | Prometheus | UI/API, debug | local only |
| 19093/tcp | 127.0.0.1 | Alertmanager | UI/API, debug | local only |
| 9100/tcp | `${LAN_SERVER_IP}` | node_exporter | scrape | Prometheus (firewalled) |
| 9115/tcp | `${LAN_SERVER_IP}` | blackbox_exporter | scrape/probe | Prometheus (firewalled) |
| 9558/tcp | `${LAN_SERVER_IP}` | systemd_exporter | scrape | Prometheus (firewalled) |
| 9633/tcp | `${LAN_SERVER_IP}` | smartctl_exporter | scrape | Prometheus (firewalled) |
| 9882/tcp | `${LAN_SERVER_IP}` | podman_exporter | scrape | Prometheus (firewalled) |

No other host port is opened. 1880/3000/8080/8081/8096/5432/6379/9093/9090
(Prometheus) are **not** published on the host.

### 7.2 Container-internal ports (never published except `127.0.0.1`)

| Service | Container port | Published as |
|---|---:|---|
| Vaultwarden | 8080 (`ROCKET_PORT`) | 127.0.0.1:18081 |
| Nextcloud (Apache) | 80 | 127.0.0.1:18082 |
| BentoPDF | 8080 | 127.0.0.1:18083 |
| Jellyfin | 8096 | 127.0.0.1:18096 |
| Paperless-ngx | 8000 | 127.0.0.1:18000 |
| Technitium | 53/udp, 53/tcp, 5380 | `${LAN_SERVER_IP}:53`, `${TAILSCALE_SERVER_IP}:53`, 127.0.0.1:15380 |
| Grafana | 3000 | 127.0.0.1:13000 |
| Prometheus | 9090 | 127.0.0.1:19090 |
| Alertmanager | 9093 | 127.0.0.1:19093 |
| ntfy | 80 | 127.0.0.1:18085 (disabled) |
| postgres | 5432 | none |
| nextcloud-cache / paperless-cache | 6379 | none |
| vaultwarden-postgres | 5432 | none |
| postgres_exporter | 9187 | none (`monitoring-network` only) |
| exporters | see §7.1 | `${LAN_SERVER_IP}`, firewalled to `${MONITORING_SUBNET}` |

If a service's real container port differs from the value above, only the
**published** side stays fixed; the mapping is corrected in the Quadlet file
after the image documentation is checked (`docs/verification.md`).

---

## 8. systemd semantics used by this design

The three dependency directives are **not** interchangeable:

- **`Wants=`** — a *weak* requirement: systemd tries to start the listed unit,
  but if it fails or is stopped, this unit still starts/stays active. Use it
  for optional companions (e.g. a dashboard next to a monitored service).
- **`Requires=`** — a *strong* requirement: if the listed unit fails to start
  or is stopped, systemd stops this unit too. Use it only for units whose
  failure makes this unit meaningless (e.g. an application and the database it
  cannot run without).
- **`After=`** — *ordering only*: do not start this unit before the listed one
  finishes activating. It does **not** pull the unit in and does **not**
  guarantee readiness (only activation order).

Therefore a database-dependent unit uses:

```ini
[Unit]
Wants=network-online.target
After=network-online.target postgres.service
Requires=postgres.service
RequiresMountsFor=/sda/appdata
```

and still implements **readiness** through a health check plus a restart
policy, because `After=postgres.service` means "after the unit activated", not
"after PostgreSQL accepted connections".

Rules applied consistently:

- Never use `After=` alone for a hard requirement; it does not start anything.
- Never use `Requires=` for a nonessential sidecar; a failed sidecar would take
  the application down.
- Never make an application `Requires=` Caddy: Caddy is the edge and must be
  able to restart without cascading container restarts.
- Quadlet-generated `.network` and `.volume` sources create automatic
  ordering/dependency for units that reference them; this is documented in
  `CONTAINER.md` §4 and must not be duplicated by hand in conflicting ways.
- Rootless user units require `loginctl enable-linger` so they start at boot
  without a login session.
- `Restart=on-failure` + `RestartSec=` is used for edge/exporter units;
  container units use Podman health checks and `AutoUpdate=registry` only for
  services whose policy allows it.

Startup order is therefore:

```text
local-fs.target (/sda mount, RequiresMountsFor)
  → networks, volumes, secret availability
    → postgres / valkey
      → applications (each with health + restart)
        → Caddy (independent, After=network-online)
          → cloudflared (After=caddy)
exporters → Prometheus → Alertmanager → Grafana
Restic timers (independent; cold-disk guard decides success)
```

---

## 9. Failure domains

| Failure | Blast radius | Recovery |
|---|---|---|
| One application container | that service only | restart unit, restore appdata from Restic if data corrupted |
| Shared PostgreSQL | Nextcloud + Paperless | restore instance from dump, then verify both apps |
| Vaultwarden PostgreSQL | Vaultwarden only | independent restore; does not touch `podman` DB |
| One Valkey instance | its one app (cache loss is tolerable) | restart, re-login, no data restore needed |
| Caddy | all HTTPS entry points; containers keep running | restart, roll back Caddyfile, snapshot rollback |
| cloudflared | public paths only | restart; LAN/Tailscale unaffected |
| Technitium | LAN/Tailscale name resolution of internal names | restart container; host external DNS unaffected |
| `/sda` unavailable | all applications and user data | do not write; investigate mount/UUID; restore from cold backup |
| System disk failure | OS, `/etc`, snapshots | reinstall from `INSTALL.md` + restore configs and appdata |
| Cold backup disk failure | backup history | replace disk, re-init repo, accept gap; keep monthly drill evidence |
| Monitoring container | no metrics/alerts | services unaffected; monitoring is not in the request path |
| Lost Restic password | **all encrypted backups** | unrecoverable; see `backup-restore.md` §9 |

Applications are never in the alerting path: Alertmanager failure must not stop
a service, and Prometheus failure must not stop Alertmanager's last config from
running.

---

## 10. Resource budget (8 GB RAM)

The budget is a **plan**, not a measurement. It must be replaced by observed
values in Phase 6 and recorded in `acceptance.md`.

| Group | Memory limit (sum) | Notes |
|---|---:|---|
| Host + kernel + zram | ~1.2-1.8 GB | zram is swap, not additional RAM capacity |
| Edge (Caddy, cloudflared, Tailscale) | ~300 MB | native |
| export + Cockpit + SSH | ~250 MB | small resident sets |
| Shared PostgreSQL | 768 MB | `shared_buffers=256MB` |
| Vaultwarden PostgreSQL | 256 MB | `shared_buffers=64MB` |
| Valkey × 2 | 256 MB | `maxmemory` 96 MB each |
| Nextcloud | 1024 MB | PHP-FPM workers bounded |
| Paperless-ngx | 1024 MB | OCR worker = 1, no Tika/Gotenberg |
| Jellyfin | 1024 MB | direct play only |
| Vaultwarden | 256 MB | |
| BentoPDF | 256 MB | public + Access |
| Technitium | 256 MB | |
| Prometheus | 768 MB | retention capped by size |
| Grafana | 256 MB | |
| Alertmanager | 128 MB | |
| ntfy (disabled) | 0 initially | 128 MB when enabled |
| Headroom | ≥ 1 GB | required for page cache and bursts |

Per-unit values, reservations, PID limits and logging limits are in
`CONTAINER.md` §9. No unit runs without a memory limit. The sum of limits
exceeds physical RAM deliberately; limits are ceilings, and the acceptance
phase checks actual pressure (`memory.current`, PSI, `free`).

---

## 11. Extension points

| Extension | Prepared mechanism | Not prepared by this design |
|---|---|---|
| New data disk / external drive | all paths are mount-point based, never `/dev/sd*`; add a mount and point `${*_DATA_ROOT}` variables at it | automatic data migration |
| New application | add service key, appdata, optional DB/cache, Quadlet file, Caddy site, scrape job, rules, backup scope | shared databases between apps |
| Second host | Ansible inventory groups + host_vars; secrets stay outside Git | clustering/HA |
| New management node | Ansible already runs as `admin` with `become` | remote bootstrapping beyond SSH |
| ntfy enabled | complete unit + secrets + Alertmanager webhook retained | initial resource cost |
| Jellyfin transcoding | documented separate chapter, GPU untouched | enabling it by default |
| Nextcloud public | enabled by decision C1 (Tunnel → Caddy, no Access) | exposure beyond the matrix |
| Additional tunnel routes | Dashboard-managed ingress, always through Caddy | direct-to-container origins |

---

## 12. Architecture decisions and their status

| # | Decision | Status | Evidence |
|---|---|---|---|
| A1 | Keep the installed Arch/Btrfs/ext4 layout; no destructive storage work | Confirmed | `HANDOVER.md` §2.2 |
| A2 | One shared PostgreSQL for `podman` apps, isolated instance for Vaultwarden | Confirmed | `HANDOVER.md` §9 |
| A3 | Two isolated Valkey instances, never shared | Confirmed | `HANDOVER.md` §10 |
| A4 | Caddy native, not containerized; only it owns 80/443 | Confirmed | `HANDOVER.md` §6.1 |
| A5 | Rootful Podman only for Technitium | Confirmed | `HANDOVER.md` §4.1 |
| A6 | One official hostname per app across all access paths | Confirmed | `HANDOVER.md` §6.4 |
| A7 | Monitoring containers join `monitoring-network` (C8); native exporters bind `${LAN_SERVER_IP}` and are firewalled to `${MONITORING_SUBNET}` | **Confirmed** (user, 2026-12-06) | `NETWORK.md` §8 |
| A8 | `backend-network` is not `Internal=true` because applications need SMTP egress; isolation is enforced by no publishing and no cross-attachment | **Advice** | C9 |
| A9 | PostgreSQL major version = newest stable supported by **all** apps at deploy time | Confirmed principle, value open | `HANDOVER.md` §9 |
| A10 | Restic runs as root because a cross-tenant backup of root-owned data cannot be done least-privilege otherwise; no separate `restic` account is created | **Advice** | C10 |
| A11 | No `ingress-network` members until a concrete need exists; networks are not created as decoration | **Advice** | C11 |

Unresolved decisions are tracked in `docs/conflicts.md`; nothing marked
**Advice** is presented as a user decision.
