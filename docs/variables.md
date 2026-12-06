# Variables and Unknowns

> **Rule:** no value in this document is invented. A value is recorded only after
> it is observed read-only, decided by the user, or verified against an official
> source. Anything else stays a placeholder and blocks the phase that needs it.

The single non-secret configuration file is `configs/env.example`; the live copy
is `/sda/appdata/homelab.env` (mode `0640 root:<deploy group>`) and is rendered
by `scripts/render-configs.sh`. **Secrets never go in this file** — they live in
the Podman secret stores and in the dedicated `0600` system files listed in
`security.md` §4.

---

## 1. Classification (required by `PROMPT.md`)

| Class | Meaning | Handling |
|---|---|---|
| **1. Auto** | Obtainable with a read-only command | run the command, paste the observed value |
| **2. User** | Only the user can decide it | ask, record, never guess |
| **3. Dashboard** | Only visible in an external console (Cloudflare, Tailscale, Telegram) | user exports it; stored as a secret, never in Git |
| **4. Credential** | Must be created and hand-copied by the user | never in Git, never printed |
| **5. Docs** | Depends on the software version at deployment time | official source + date recorded in `verification.md` |

---

## 2. Environment inventory

### 2.1 Class 1 — read-only from the server

| Variable | Meaning | Command | Recorded value |
|---|---|---|---|
| `SDB_UUID` | Btrfs system partition UUID | `findmnt -no UUID /` (or `lsblk -no UUID /dev/sdb2` after confirming the device) | `${SDB_UUID}` |
| `SDA_UUID` | ext4 data partition UUID | `findmnt -no UUID /sda` | `${SDA_UUID}` |
| `ADMIN_UID` | existing admin UID | `id -u admin` | `${ADMIN_UID}` |
| `ADMIN_GID` | existing admin primary GID | `id -g admin` | `${ADMIN_GID}` |
| `LAN_SERVER_IP` | server address on the LAN | `ip -4 -o addr show scope global` (pick the LAN interface; confirm with the router) | `${LAN_SERVER_IP}` |
| `LAN_SUBNET` | LAN CIDR | `ip -4 -o addr show scope global` | `${LAN_SUBNET}` |
| `ROUTER_IP` | default gateway / DHCP+upstream-DNS owner | `ip route show default` | `${ROUTER_IP}` |
| `TAILSCALE_SERVER_IP` | server's tailnet address (after Tailscale is installed) | `tailscale ip -4` | `${TAILSCALE_SERVER_IP}` |
| `CURRENT_DNS` | what the host and router actually use | `resolvectl status`; `cat /etc/resolv.conf`; router UI | `${CURRENT_DNS}` |
| `COLD_BACKUP_UUID` | external disk UUID (when attached) | `lsblk -o NAME,FSTYPE,UUID,MOUNTPOINTS` | `${COLD_BACKUP_UUID}` |
| `PODMAN_SUBUID_RANGE` / `PODMAN_SUBGID_RANGE` | subordinate IDs of `podman` | `grep '^podman:' /etc/subuid /etc/subgid` | `${PODMAN_SUBUID_RANGE}` |
| `VAULTWARDEN_SUBUID_RANGE` / `VAULTWARDEN_SUBGID_RANGE` | subordinate IDs of `vaultwarden` | same, for `vaultwarden` | `${VAULTWARDEN_SUBUID_RANGE}` |
| `PROXY_TRUSTED_CIDR` | source address a container observes for Caddy | Phase 4 diagnostic (`NETWORK.md` §5.3) | `${PROXY_TRUSTED_CIDR}` |
| `MONITORING_SUBNET` | fixed subnet for `monitoring-network` | must not collide with the LAN | `10.89.0.0/24` |

Never (re)partition, format or mount-write a disk to discover a UUID. If the
cold disk is not attached, the value stays open and Phase 7 is deferred.

### 2.2 Class 2 — decided by the user

| Variable | Meaning | Constraint | Value |
|---|---|---|---|
| `DOMAIN` | the single official domain suffix | registered, owned by the user, managed in Cloudflare | `${DOMAIN}` |
| `CLOUDFLARE_ZONE` | the Cloudflare zone for `DOMAIN` | same zone as `DOMAIN` | `${CLOUDFLARE_ZONE}` |
| `ACME_EMAIL` | contact for ACME | a mailbox the user reads | `${ACME_EMAIL}` |
| `ALERT_EMAIL` | notification destination for Alertmanager | a mailbox the user reads | `${ALERT_EMAIL}` |
| `TIMEZONE` | host/application timezone | matches `/etc/localtime` | `${TIMEZONE}` |
| `PODMAN_UID` / `PODMAN_GID` | service account IDs | unused, system range, recorded once | `${PODMAN_UID}` |
| `VAULTWARDEN_UID` / `VAULTWARDEN_GID` | isolated account IDs | unused, distinct from `podman` | `${VAULTWARDEN_UID}` |
| `NETWORK_UID` / `NETWORK_GID` | shared Caddy/cloudflared account (C2) | unused, distinct; equals `CADDY_UID`/`CLOUDFLARED_UID` in the shared-account mode | `${NETWORK_UID}` |
| `CADDY_UID` / `CADDY_GID` | Caddy account | same as `NETWORK_*` in default mode | `${CADDY_UID}` |
| `CLOUDFLARED_UID` / `CLOUDFLARED_GID` | cloudflared account | same as `NETWORK_*` in default mode | `${CLOUDFLARED_UID}` |
| `PAPERLESS_UID` / `PAPERLESS_GID` | container UID mapping for Paperless | from image docs, not guessed | `${PAPERLESS_UID}` |
| `JELLYFIN_UID` / `JELLYFIN_GID` | container UID mapping | from image docs | `${JELLYFIN_UID}` |
| `COLD_BACKUP_MOUNTPOINT` | mount point for the 1 TB disk | a new path, never under `/sda` or `/` | `${COLD_BACKUP_MOUNTPOINT}` |
| `TELEGRAM_CHAT_ID` | notification destination | numeric chat ID | `${TELEGRAM_CHAT_ID}` |
| `NOTIFY_DOMAIN` | sending subdomain | defaults to `notify.${DOMAIN}`; must be onboardable | `${NOTIFY_DOMAIN}` |
| `RESTIC_REPOSITORY` | repository path on the cold disk | `${COLD_BACKUP_MOUNTPOINT}/restic/homelab` | `${RESTIC_REPOSITORY}` |

UID/GID decisions must be made from the **observed** used-ID list
(`security.md` §2.2); a number in this table is not an assignment.

### 2.3 Class 3 — external Dashboard

| Variable | Source | Storage | Notes |
|---|---|---|---|
| `CLOUDFLARE_TUNNEL_TOKEN` | Cloudflare Dashboard → Tunnels → token | `/etc/cloudflared/cloudflared.env` `0600` | remote-managed tunnel; never in Git |
| `CLOUDFLARE_DNS_API_TOKEN` | Cloudflare → My Profile → API Tokens | `/etc/caddy/env` `0640` | permissions: `Zone.Zone:Read` + `Zone.DNS:Edit`, limited to `CLOUDFLARE_ZONE` |
| `CLOUDFLARE_EMAIL_SENDING_TOKEN` | Cloudflare → Email Service → Email Sending | Podman secrets per service + Alertmanager secret | permission `Email Sending: Edit`; never reuse the DNS token |
| `TELEGRAM_BOT_TOKEN` | @BotFather | Alertmanager secret | never in Git |
| Cloudflare plan | Dashboard → zone → plan | `variables.md` + `acceptance.md` | determines the 100/200 MB/5 GB upload ceiling |
| Cloudflare Access identity | Zero Trust → IdP/policy | documented in `acceptance.md` | at least one authorized identity |

### 2.4 Class 4 — credentials created by the user

| Credential | Who creates it | Where the user keeps it |
|---|---|---|
| `root`, `admin` account passwords | user | handwritten, off-server |
| Vaultwarden owner account | user via first-run registration | handwritten |
| Nextcloud admin account | user | handwritten |
| Paperless admin account | user | handwritten |
| Grafana admin account | user | handwritten |
| Restic repository password | generated once (`openssl rand -hex 32`) | handwritten, at least two places; on server only as `0600` file for automation |
| PostgreSQL superuser password | generated once | handwritten |
| Cloudflare account recovery/2FA codes | user | handwritten |
| Telegram bot recovery | user | handwritten |

All other service passwords are generated (`openssl rand -hex 32`) and stored
only as Podman secrets. None of them is a substitute for the user's own account
passwords.

### 2.5 Class 5 — must be checked from official docs at deployment

| Variable | Depends on | Verification record |
|---|---|---|
| `POSTGRES_TAG` | **18** (user decision 2026-12-06); pin the exact 18.x tag/digest | `verification.md` §PostgreSQL |
| `NEXTCLOUD_TAG` | current stable Nextcloud release | `verification.md` §Nextcloud |
| `PAPERLESS_TAG` | current stable Paperless-ngx | `verification.md` §Paperless |
| `VAULTWARDEN_TAG` | current stable Vaultwarden release | `verification.md` §Vaultwarden |
| `VALKEY_TAG` | current stable Valkey | `verification.md` §Valkey |
| `PROMETHEUS_TAG` | current stable Prometheus | `verification.md` §Prometheus |
| `ALERTMANAGER_TAG` | current stable Alertmanager | `verification.md` §Alertmanager |
| `GRAFANA_TAG` | current stable Grafana | `verification.md` §Grafana |
| `POSTGRES_EXPORTER_TAG` | current stable postgres_exporter | `verification.md` §Monitoring |
| `TIKA_TAG` | optional Tika image tag (disabled) | `verification.md` §Paperless |
| `GOTENBERG_TAG` | optional Gotenberg image tag (disabled) | `verification.md` §Paperless |
| `TECHNITIUM_TAG` | current stable Technitium | `verification.md` §Technitium |
| `JELLYFIN_TAG` | current stable Jellyfin | `verification.md` §Jellyfin |
| `NTFY_TAG` | current stable ntfy (disabled) | `verification.md` §ntfy |
| `BENTOPDF_IMAGE`, `BENTOPDF_TAG`, `BENTOPDF_CONTAINER_PORT` | `bentopdf/bentopdf-simple`, `latest` (pin digest), `8080`; confirm the Docker Hub namespace | `verification.md` §8.1 |
| `CADDY_VERSION`, `XCADDY_VERSION`, `CLOUDFLARE_DNS_MODULE_VERSION` | Caddy + caddy-dns/cloudflare releases | `verification.md` §Caddy |
| `PODMAN_VERSION` / Quadlet key support | installed `podman --version` | `verification.md` §Quadlet |
| `_FILE` variables | each application's current docs | `verification.md` per app |
| OCR language package availability | pinned Paperless image | `verification.md` §Paperless |
| Cloudflare upload limits | current plan | `acceptance.md` |

**Never** resolve a Class 5 value from memory: re-fetch the official page on the
deployment date and write the date next to it.

---

## 3. Completed `env.example` (non-secret template)

```dotenv
# ---------------------------------------------------------------------------
# HomeLab non-secret configuration. Copy to /sda/appdata/homelab.env, fill in,
# chmod 0640 root:<deploy group>. NEVER put a password or token in this file.
# ---------------------------------------------------------------------------

# Identity and location
DOMAIN=${DOMAIN}
CLOUDFLARE_ZONE=${CLOUDFLARE_ZONE}
ACME_EMAIL=${ACME_EMAIL}
TIMEZONE=${TIMEZONE}
NOTIFY_DOMAIN=notify.${DOMAIN}

# Addresses (Class 1/2)
LAN_SERVER_IP=${LAN_SERVER_IP}
LAN_SUBNET=${LAN_SUBNET}
ROUTER_IP=${ROUTER_IP}
TAILSCALE_SERVER_IP=${TAILSCALE_SERVER_IP}
TAILSCALE_CIDR=100.64.0.0/10
PROXY_TRUSTED_CIDR=${PROXY_TRUSTED_CIDR}
MONITORING_SUBNET=10.89.0.0/24

# Accounts (Class 2)
ADMIN_UID=${ADMIN_UID}
ADMIN_GID=${ADMIN_GID}
PODMAN_UID=${PODMAN_UID}
PODMAN_GID=${PODMAN_GID}
VAULTWARDEN_UID=${VAULTWARDEN_UID}
VAULTWARDEN_GID=${VAULTWARDEN_GID}
NETWORK_UID=${NETWORK_UID}
NETWORK_GID=${NETWORK_GID}
CADDY_UID=${CADDY_UID}
CADDY_GID=${CADDY_GID}
CLOUDFLARED_UID=${CLOUDFLARED_UID}
CLOUDFLARED_GID=${CLOUDFLARED_GID}
PAPERLESS_UID=${PAPERLESS_UID}
PAPERLESS_GID=${PAPERLESS_GID}
JELLYFIN_UID=${JELLYFIN_UID}
JELLYFIN_GID=${JELLYFIN_GID}

# Storage (Class 1/2)
SDB_UUID=${SDB_UUID}
SDA_UUID=${SDA_UUID}
COLD_BACKUP_UUID=${COLD_BACKUP_UUID}
COLD_BACKUP_MOUNTPOINT=${COLD_BACKUP_MOUNTPOINT}
RESTIC_REPOSITORY=${RESTIC_REPOSITORY}

# Image versions (Class 5; fill only after verification)
POSTGRES_TAG=18
VAULTWARDEN_TAG=${VAULTWARDEN_TAG}
NEXTCLOUD_TAG=${NEXTCLOUD_TAG}
PAPERLESS_TAG=${PAPERLESS_TAG}
VALKEY_TAG=${VALKEY_TAG}
PROMETHEUS_TAG=${PROMETHEUS_TAG}
ALERTMANAGER_TAG=${ALERTMANAGER_TAG}
GRAFANA_TAG=${GRAFANA_TAG}
TECHNITIUM_TAG=${TECHNITIUM_TAG}
JELLYFIN_TAG=${JELLYFIN_TAG}
NTFY_TAG=${NTFY_TAG}
BENTOPDF_IMAGE=bentopdf/bentopdf-simple
BENTOPDF_TAG=latest
BENTOPDF_CONTAINER_PORT=8080

# Optional paths / limits
JELLYFIN_DATA_ROOT=/sda/data/jellyfin
NEXTCLOUD_DATA_ROOT=/sda/data/nextcloud
PAPERLESS_DATA_ROOT=/sda/data/paperless-ngx
PROMETHEUS_RETENTION_TIME=90d
PROMETHEUS_RETENTION_SIZE=15GB
```

---

## 4. Variables that must **not** be collected or stored

- any real token or password in `env.example`, Git, shell history, chat, logs;
- the Cloudflare DNS token inside the Caddyfile;
- the Telegram token inside `alertmanager.yml`;
- the Restic password inside a unit, script, or crontab;
- a "temporary" admin account with a shared password;
- a guessed UID/GID "because it usually works";
- a domain, IP, UUID or certificate fingerprint copied from another deployment.

---

## 5. Open-variable gate

A phase may not start while a variable it uses is still `${...}`. The mapping:

| Phase | Blocking variables |
|---|---|
| 0 | none (this phase produces Class 1 values) |
| 1 | `*_UID`, `*_GID`, `*_SUBUID_RANGE`, `SDA_UUID`, `LAN_SUBNET` |
| 2 | `POSTGRES_TAG` (for secret/DB image), `SDA_UUID` |
| 3 | `POSTGRES_TAG`, database names, `*_UID`s |
| 4 | all image tags, `DOMAIN`, `PROXY_TRUSTED_CIDR`, BentoPDF fields |
| 5 | `DOMAIN`, `CLOUDFLARE_ZONE`, `LAN_*`, `TAILSCALE_*`, `ACME_EMAIL`, tokens |
| 6 | `TELEGRAM_CHAT_ID`, SMTP token, notification addresses |
| 7 | `COLD_BACKUP_UUID`, `COLD_BACKUP_MOUNTPOINT`, `RESTIC_REPOSITORY` |
| 8 | none new |
| 9 | all of the above |

If a value cannot be obtained, the phase stays **Pending**; the documentation
does not fill the gap with a plausible number.
