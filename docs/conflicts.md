# Conflicts, Ambiguities and Required Decisions

> **Rule (PROMPT.md §16-§17):** when requirements conflict, list the conflict,
> its impact and the verifiable evidence; do not silently pick one. This file is
> the decision register. Nothing here is a user approval until the user records
> it in §3.

---

## 1. Conflict register

### C1 — Is Nextcloud published through Cloudflare Tunnel?

| Source | Statement |
|---|---|
| `HANDOVER.md` §6.5 table | Nextcloud: **允许** (allowed) |
| `PROMPT.md` "公网发布矩阵" | Nextcloud: **禁止，保留未来可选配置** (forbidden, keep a future option) |
| `PROMPT.md` "Nextcloud" | "允许 Cloudflare Tunnel 公网发布。不使用 Cloudflare Access 保护 Nextcloud。" |
| `PROMPT.md` "Cloudflare 上传限制" | large files should prefer LAN/Tailscale; public behavior must be tested |

**Conflict:** the matrix forbids it while the Nextcloud section allows it, and
the same document explicitly says not to use Access for Nextcloud.

**Impact:**

- If published: Nextcloud file contents are reachable from the Internet behind
  application authentication only (no Access). Attack surface, brute force,
  upload limits and Cloudflare edge exposure all increase.
- If not published: LAN/Tailscale access is unaffected; the "future option"
  remains documented.

**Decision (2026-12-06): published.** The user chose the "published without
Access" option: Nextcloud is
published through Cloudflare Tunnel, **without** Cloudflare Access, matching the
Nextcloud section and resolving the matrix contradiction in favour of publishing.
The Caddy site, Tunnel route and public DNS steps are implemented in
`configs/caddy/Caddyfile` and `NETWORK.md` §6/§12. The risk below is accepted;
large-upload tests remain mandatory.

Rate limiting and large-upload behaviour remain verification items.

---

### C2 — One `network` account or separate `caddy`/`cloudflared` accounts?

| Source | Statement |
|---|---|
| `PROMPT.md` project background | create a `network` account; it runs cloudflared, Tailscale and Caddy |
| `PROMPT.md` "服务账户、UID/GID" | lists `caddy` **and** `cloudflared` as separate accounts |
| `HANDOVER.md` §1.3 | only `podman` and `vaultwarden` are named as new accounts |
| `HANDOVER.md` §6.1/§6.2 | each native service uses "an independent system account" |

**Impact:** account model, UID/GID variables, unit `User=`, `/etc/caddy` and
`/etc/cloudflared` group ownership, and the secret-file permissions.

**Default:** one `network` account (UID/GID = `${NETWORK_UID}`/`${NETWORK_GID}`),
with `CADDY_UID`/`CADDY_GID` and `CLOUDFLARED_UID`/`CLOUDFLARED_GID` set to the
same values. Every unit template uses the `CADDY_*`/`CLOUDFLARED_*` variables,
so switching to separate accounts later is a variable change plus `chown`, not a
rewrite. `security.md` §2.1 records both modes.

**Decision:** **single `network` account** (user, 2026-12-06). The optional
separate-account mode is retained only as documentation, not as the deployment
model.

---

### C3 — BentoPDF image, port and data path

**Problem:** the baseline does not name the image, tag, internal port or data
path.

**Resolution (user, 2026-12-06):** use the Docker Hub repository
`https://hub.docker.com/r/bentopdf/bentopdf-simple`. The official project docs
document the self-hosted image as `ghcr.io/alam00000/bentopdf-simple` (GHCR
recommended) with Docker Hub alternative `bentopdfteam/bentopdf-simple`; the
user-selected `bentopdf/bentopdf-simple` namespace must therefore be confirmed
as the intended repository at pull time. Documented container port is **8080**;
the app is stateless (optional `config.json` only). `BENTOPDF_IMAGE`,
`BENTOPDF_TAG=latest` and `BENTOPDF_CONTAINER_PORT=8080` are set in
`configs/env.example`; the digest is recorded at deploy.

**Impact:** BentoPDF is now deployable, but remains public **only through
Cloudflare Access**. Rate limiting is still a separate pending item
(`NETWORK.md` §9.3).

**Decision:** image namespace `bentopdf/bentopdf-simple`, port `8080`, tag
`latest` pinned by digest (user, 2026-12-06).

---

### C4 — Production image tags for pinned services

**Problem:** "fixed stable version" is a policy, not a version. The actual tag
must be chosen on the deployment date.

**Impact:** reproducibility, migration compatibility, rollback.

**Default:** every template uses `${SERVICE_TAG}` and the deployment is blocked
until each tag is verified and recorded with tag + digest in
`verification.md`.

**Decision:** `${DECISION_C4}` (**deferred to deployment**, expected)

---

### C5 — `docs/network.md` vs `docs/NETWORK.md`, and `config/` vs `configs/`

| Source | Reference |
|---|---|
| `INSTALL.md` "More to Read" | `CONTAINER.md`, `NETWORK.md`, `MANAGE.md` (uppercase) |
| `PROMPT.md` deliverables | `docs/architecture.md`, `docs/storage.md`, `docs/network.md`, ... (lowercase) and `configs/...` |
| `INSTALL.md` copy instructions | `../config/etc/ssh/...`, `../config/etc/sysctl.d/...`, etc. (`config/`, singular) |

**Resolution (no existing file changed):**

- `docs/NETWORK.md` is the network document. On the target Windows/NTFS
  workstation `network.md` and `NETWORK.md` are the same file, and the exact
  `INSTALL.md` link resolves. `README.md` documents it as fulfilling the
  `docs/network.md` deliverable.
- `docs/CONTAINER.md` and `docs/MANAGE.md` are created to satisfy the
  `INSTALL.md` links.
- `config/` holds the host files that `INSTALL.md` copies **verbatim**
  (SSH, sysctl, journald, logind). `configs/` holds deployment templates
  (Quadlet, Caddy, Prometheus, Alertmanager, Grafana, Ansible, systemd units).
- No existing document was edited.

**Residual risk:** a case-sensitive Markdown viewer that expects exactly
`docs/network.md` will not find it; the README map makes the mapping explicit.
Splitting into two files with different case is not attempted because Git on a
case-insensitive filesystem cannot represent it safely.

**Decision:** resolved by this mapping; no user action required.

---

### C6 — PostgreSQL major version

| Source | Statement |
|---|---|
| `HANDOVER.md` §9 | user once wanted 18, but the confirmed principle is "newest stable major supported by all apps" |
| Official support (2026-12-06) | Nextcloud 35 supports 14-18 (18 recommended); Paperless-ngx requires ≥14 and its official compose pins 18; Vaultwarden publishes no range; PostgreSQL 18 is stable and supported; 19 is the newest stable release but outside Nextcloud's documented range |

**Impact:** data format, upgrade path, image tag, backup/restore.

**Resolution:** `${POSTGRES_TAG}` = **PostgreSQL 18.x at this verification date**,
because it is the newest major documented as supported by the confirmed
applications. This is not a permanent decision: re-check the matrix on the
deployment date, and if Vaultwarden's (or any app's) support changes, pick the
newest major that all three support. Do not upgrade a running cluster by changing
the tag.

**Decision:** **PostgreSQL 18** (user, 2026-12-06). The exact 18.x tag/digest is
pinned at deploy; the application support matrix is re-checked on that date.

---

### C7 — All `${...}` values

**Problem:** the baseline deliberately provides no real domain, IP, UUID, UID,
token or version.

**Impact:** deployment cannot proceed past Phase 0/1 without them.

**Default:** every placeholder stays open; the phase that needs it is blocked
(`variables.md` §5).

**Decision:** collected per `variables.md`; no guessing.

---

### C8 — `monitoring-network` membership vs rootless scrape reachability

| Source | Statement |
|---|---|
| `HANDOVER.md` §5.2 | monitoring-network contains Prometheus, Grafana, Alertmanager and necessary targets |
| Technical reality | native exporters must listen on loopback; a rootless bridge container cannot reliably reach host loopback; publishing exporters on a non-loopback address weakens the firewall story |

**Impact:** isolation of monitoring containers vs reliability of scraping.

**Resolution (user, 2026-12-06):** the monitoring services **join
`monitoring-network`**. Prometheus, Grafana, Alertmanager and postgres_exporter
are on that network. Native exporters listen on `${LAN_SERVER_IP}` (not
`0.0.0.0`), and firewalld opens their ports only to `${MONITORING_SUBNET}`.
Prometheus scrapes them at `${LAN_SERVER_IP}:<port>`; postgres_exporter is
dual-homed on `backend-network` + `monitoring-network` and publishes nothing.
Grafana is loopback-published for Caddy; Prometheus/Alertmanager are
loopback-published only for SSH-tunnel debugging. Details in `NETWORK.md` §8 and
`monitoring.md` §2.

**Decision:** **`monitoring-network`** (user, 2026-12-06). Verify the fixed
subnet `10.89.0.0/24` does not collide with the LAN during Phase 0.

---

### C9 — `backend-network` cannot be `Internal=true`

**Problem:** the baseline says the backend network must not be exposed, but an
internal-only Podman network also blocks outbound traffic, breaking SMTP and
updates for Nextcloud/Paperless.

**Resolution:** the network is a normal bridge with **no published port**, only
the named services attached, and no route from Caddy. Exposure prevention comes
from publishing policy, not from `Internal=true`. Documented in `NETWORK.md` §2.

**Decision:** resolved technically; no architecture change.

---

### C10 — No dedicated `restic` account

**Problem:** the baseline lists a "restic backup account (if needed)".

**Resolution:** not created. Restic must read root-owned `/etc`, Caddy state and
all appdata; a dedicated unprivileged account would need broader ACLs than a
hardened root unit. The backup unit runs as root with strict sandboxing; no
interactive account exists. See `security.md` §2.4.

**Decision:** resolved; revisit only if the user requires it.

---

### C11 — `ingress-network` has no member

**Problem:** the baseline requires the network to be established, but Caddy is
native and applications publish loopback ports; attaching applications would
create all-to-all connectivity the baseline forbids.

**Resolution:** create `ingress-network` as a Quadlet `.network` unit with no
members; use it only when a concrete future service needs it. This is documented
as an `Advice` in `architecture.md` A11.

**Decision:** resolved; a new member is a design change.

---

### C12 — Tunnel origin: TLS origin server name availability

**Problem:** the design uses `https://127.0.0.1:443` with the origin server name
set to the public hostname, so Caddy's public certificate is validated and TLS
verification is never disabled. The Dashboard capability was uncertain.

**Resolution (user, 2026-12-06):** the Tunnel supports the origin server name.
Both public routes use:

```text
service:            https://127.0.0.1:443
origin server name: <the same official hostname>
```

No HTTP fallback and no TLS verification bypass are used. The former fallback
text was removed from the Caddyfile.

**Decision:** HTTPS origin + origin server name (user, 2026-12-06).

---

### C13 — Label typo in the baseline

`PROMPT.md` defines the status label "To be provided by uver". This document set
uses the intended spelling **"To be provided by user"** everywhere. This is a
label correction only; no requirement changes.

---

### C14 — Image priority wording

`HANDOVER.md` §4.3 lists official image first and official Alpine second;
`PROMPT.md` §镜像选择 lists official Alpine first. Both agree that an official,
supported image is mandatory and Alpine is preferred when official. The
deployment sets the priority as: **official image of the project; official
Alpine variant; official other-distro variant; trusted third party only with a
recorded justification.** Where the official Debian variant is technically safer
(e.g. PostgreSQL locale support), the deviation is documented in
`verification.md` and `acceptance.md`.

**Decision:** resolved.

---

### C15 — Cloudflare Email Service is Beta and the free plan is limited

**Problem:** the baseline chooses a Beta service and a free plan, while
notification delivery is an acceptance gate.

**Resolution:** documented explicitly; every service must send a real test
message; if delivery fails, the Outlook legacy SMTP fallback is retained
(`MAIL.md`-style section in `monitoring.md` §10) and the failure is recorded. The
service remains "Beta" in `verification.md` and no availability guarantee is
claimed.

**Decision:** accepted by the baseline; risk tracked.

---

## 2. Technical incompatibilities and how they are handled

| Issue | Handling |
|---|---|
| Rootless container cannot reach loopback-only host exporters | exporters listen on `${LAN_SERVER_IP}`; firewalld restricts access to `${MONITORING_SUBNET}` (C8) |
| `MemoryReservation=` is not a Quadlet key | not used; memory limits use `Memory=`/`[Service] MemoryMax` and the doc says so (no invented key) |
| node_exporter's systemd collector is **disabled by default** | the design simply does not enable it; no `--no-collector.systemd` myth |
| Podman socket read-only mount does not limit API capability | podman-exporter is Pending; the socket risk is stated; alternative documented (`security.md` §5.4) |
| Cloudflare Free upload limit (100 MB) vs Nextcloud large files | LAN/Tailscale preferred; public path tested; limits recorded |
| `POSTGRES_HOST_FILE` does not exist in the Nextcloud image | only the documented `_FILE` allow-list is used |
| Vaultwarden `ROCKET_PORT_FILE` is not supported | `ROCKET_PORT` is a plain number; only data secrets use `_FILE` |
| PostgreSQL Alpine/musl locale constraints | official Debian variant chosen and documented |
| Technitium environment variables are read only on first start | admin password is set from the secret before first start; later changes use the UI |
| `caddy add-package` is experimental | pinned `xcaddy` build; `add-package` not the primary method |

---

## 3. Decision record (to be completed by the user)

| ID | Decision | Value / choice | Date | Approved by |
|---|---|---|---|---|
| C1 | Nextcloud public | published through Tunnel, **no** Cloudflare Access | 2026-12-06 | user |
| C2 | Account model | single `network` account | 2026-12-06 | user |
| C3 | BentoPDF image/port | `bentopdf/bentopdf-simple`, port 8080, tag `latest` pinned by digest | 2026-12-06 | user |
| C6 | PostgreSQL major | 18 | 2026-12-06 | user |
| C8 | Monitoring network mode | `monitoring-network` (fixed subnet 10.89.0.0/24) | 2026-12-06 | user |
| C12 | Tunnel origin mode | HTTPS origin + origin server name | 2026-12-06 | user |
| C4 | Pinned tags | recorded in `verification.md` | | |

Until a row is filled, the corresponding phase is **not** complete, even if the
default behavior has been implemented and tested.
