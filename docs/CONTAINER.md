# Containers, Quadlet and Services

> **Status:** runtime boundaries and service design are **Confirmed**; image
> tags, internal UIDs and several vendor flags are **To be checked from docs**
> at deployment. Files under `configs/quadlet/` are
> **templates**: `${...}` values are rendered by `scripts/render-configs.sh`
> before installation.

---

## 1. Boundaries

| Owner | Runtime | Store | Networks | Secrets | Units |
|---|---|---|---|---|---|
| `podman` | rootless | `/sda/containers/storage/podman` | `backend-network`, `monitoring-network` | own store | `~podman/.config/containers/systemd/` |
| `vaultwarden` | rootless | `/sda/containers/storage/vaultwarden` | `vaultwarden-network` | own store | `~vaultwarden/.config/containers/systemd/` |
| `root` | rootful | `/sda/containers/storage/rootful` | default bridge + published 53 | rootful store (Technitium admin only) | `/etc/containers/systemd/` |

Rules:

- A container never runs as `admin`.
- An ordinary application never runs rootful; Technitium is the only exception.
- A rootless container never mounts the Podman socket, `/etc`, `/var/lib` or
  `/sda` as a whole.
- The two rootless accounts never share an image store, network or secrets.
- Rootful Podman must not be used for convenience; any new rootful container is
  a design change requiring approval.

Enable linger so user units start at boot without a login session:

```bash
sudo loginctl enable-linger podman vaultwarden
loginctl show-user podman --property=Linger
loginctl show-user vaultwarden --property=Linger
```

---

## 2. Podman configuration files

| File | Purpose |
|---|---|
| `~<owner>/.config/containers/storage.conf` | image store on `/sda` (see `storage.md` §4) |
| `~<owner>/.config/containers/containers.conf` | `[engine] events_logger="journald"`, `log_driver="journald"`; `[engine.runtimes]` default `crun`; healthcheck defaults |
| `~<owner>/.config/containers/policy.json` | image signature policy; keep the distribution default unless a verified policy is added |
| `/etc/containers/registries.conf.d/` | registry mirrors only with a verified source; no unqualified image pulls |
| `/etc/containers/storage.conf` | rootful store on `/sda` (approval-gated) |

Do not set `log_driver="k8s-file"`; journald is the only log path. Do not enable
`events_logger="file"` without rotation.

---

## 3. Image and version policy

Priority (per baseline): official image of the project → official Alpine variant
of that image → official other-distro variant → a trustworthy third party only
with a recorded justification. Alpine is preferred **only** when the project
publishes it; a community alt-image is not acceptable merely because it is
smaller.

| Service | Image | Tag policy | Pinned? |
|---|---|---|---|
| Vaultwarden | `vaultwarden/server` | fixed stable `${VAULTWARDEN_TAG}` | yes |
| Vaultwarden PostgreSQL | `postgres` | fixed `${POSTGRES_TAG}` (see C6) | yes |
| Shared PostgreSQL | `postgres` | same major as above | yes |
| Nextcloud | `nextcloud` | fixed `${NEXTCLOUD_TAG}-apache` | yes |
| Nextcloud cache | `valkey/valkey` | fixed `${VALKEY_TAG}-alpine` | yes |
| Paperless cache | `valkey/valkey` | same | yes |
| Paperless-ngx | `ghcr.io/paperless-ngx/paperless-ngx` | fixed `${PAPERLESS_TAG}` | yes |
| BentoPDF | `bentopdf/bentopdf-simple` | `${BENTOPDF_TAG}` (`latest`, pinned by digest) | yes (C3) |
| Jellyfin | `jellyfin/jellyfin` | `${JELLYFIN_TAG}` (latest permitted, but pin in production) | recommended |
| Technitium | `technitium/dns-server` | fixed `${TECHNITIUM_TAG}` | yes |
| Prometheus | `prom/prometheus` | fixed `${PROMETHEUS_TAG}` | yes |
| Alertmanager | `prom/alertmanager` | fixed `${ALERTMANAGER_TAG}` | yes |
| Grafana | `grafana/grafana` | fixed `${GRAFANA_TAG}` | yes |
| ntfy (disabled) | `binwiederhier/ntfy` | fixed `${NTFY_TAG}` | yes |

Notes:

- Every deployed image is recorded by **tag and digest** in
  `docs/verification.md` and `docs/acceptance.md`.
- `latest` is never used for a pinned service. Where the baseline permits
  `latest`, pinning is still required for reproducible rollback; "allowed" is
  not "uncontrolled".
- Alpine variants: use the official `-alpine` tag only when the vendor
  publishes it. PostgreSQL's official Alpine variant has a musl locale
  constraint; the default official Debian variant is chosen and this deviation
  (`Advice`, documented) is preferable to a locale problem. Record the choice.
- Never pull an image from an unofficial mirror or a `:latest` tag that has no
  recorded digest.
- Image update = backup + tag change + start + verification + rollback plan.

---

## 4. Quadlet design

### 4.1 Type applicability

| Type | Used? | Decision |
|---|---|---|
| `.container` | **yes** | every service |
| `.network` | **yes** | `backend-network`, `vaultwarden-network`, `monitoring-network` |
| `.volume` | **no** | all persistent state is on `/sda` explicit bind mounts, which are visible, backed up and permission-controlled; named volumes would hide the path |
| `.pod` | **no** | no shared pod namespace is needed; systemd provides ordering; pods would share network and weaken isolation |
| `.kube` | **no** | no Kubernetes/`kubectl` artifacts are used |
| `.build` | **no** | images are pulled pinned; no host build is required (Caddy is native, not a container) |
| `.image` | **no** | pinning is done by tag/digest in `Image=`; `.image` would add another state layer without benefit |
| `.artifact` | **no** | no OCI artifact is used |

These "no" decisions are deliberate and reviewed; adding any of them is a change
to this document.

### 4.2 File placement

| Unit | Live path (rendered) |
|---|---|
| `backend-network.network` | `~podman/.config/containers/systemd/` |
| `vaultwarden-network.network` | `~vaultwarden/.config/containers/systemd/` |
| `postgres.container`, app/cache/monitoring units | `~podman/.config/containers/systemd/` |
| `vaultwarden*.container` | `~vaultwarden/.config/containers/systemd/` |
| `technitium.container` | `/etc/containers/systemd/` |

After any add/change:

```bash
sudo -u podman systemctl --user daemon-reload
sudo -u vaultwarden systemctl --user daemon-reload
sudo systemctl daemon-reload
```

The generator creates `<name>.service` from `<name>.container`; `systemctl
enable` does **not** work on generated units. Autostart comes from
`[Install] WantedBy=default.target` (rootless) or `WantedBy=multi-user.target`
(rootful), applied at `daemon-reload`/boot.

### 4.3 Standard unit skeleton

```ini
[Unit]
# What breaks if this unit fails? Document it here.
Description=<app> (<one-sentence purpose>)
Wants=network-online.target
After=network-online.target postgres.service
Requires=postgres.service
RequiresMountsFor=/sda/appdata/<app>
StartLimitIntervalSec=300
StartLimitBurst=5

[Container]
ContainerName=<app>
Image=<image>:<tag>
PublishPort=127.0.0.1:18xxx:<container_port>
Network=backend-network
Volume=/sda/appdata/<app>:/config:rw
EnvironmentFile=/sda/appdata/<app>/app.env
Secret=<app>-postgres,type=mount,target=/run/secrets/<app>-postgres
HealthCmd=<real check>
HealthInterval=30s
HealthRetries=5
HealthStartPeriod=60s
HealthOnFailure=restart
LogDriver=journald
LogOpt=tag=<app>

[Service]
Restart=always
RestartSec=5s
TimeoutStartSec=180
MemoryMax=1024M
MemoryHigh=900M
PidsLimit=512
CPUQuota=150%

[Install]
WantedBy=default.target
```

Rules:

- `Description=` must be `<server name> (<real one-sentence introduction>)`.
  `(rootless)`, `(container)`, `(Podman)` are forbidden — they explain nothing.
- `PublishPort` is always `127.0.0.1:` for applications.
- `RequiresMountsFor` includes every `/sda` path the unit binds.
- `Wants`/`Requires`/`After` follow the semantics in `architecture.md` §8.
- `MemoryMax` is mandatory; `MemoryHigh` is set where a burst is expected.
  (`MemoryReservation` is **not** a Quadlet key and is not used; reservations
  are expressed only if the version in use supports them through
  `PodmanArgs=--memory-reservation`, which is not part of this design.)
- `PidsLimit`, `CPUQuota` (a `[Service]` key) and logging limits are mandatory.
- `HealthOnFailure=restart` requires a Podman version that supports the health
  failure action; verify with `podman run --help | grep -i health`.
- Never put a secret value in `Environment=`; use `Secret=` or
  `EnvironmentFile=` with a `0600` file that contains no secret (or a secret
  path).
- Do not use `--privileged`, `--cap-add` or `SecurityLabelDisable` without a
  written justification.

### 4.4 Secret consumption matrix (verified upstream support)

| Service | Variable | Secret |
|---|---|---|
| Vaultwarden | `DATABASE_URL_FILE` (generic `_FILE` support) | `vaultwarden-postgres-url` (full URL) |
| Vaultwarden | `SMTP_PASSWORD_FILE` | `vaultwarden-smtp` |
| Vaultwarden | **no** `ADMIN_TOKEN` at all | — |
| Vaultwarden PostgreSQL | `POSTGRES_PASSWORD_FILE` | `vaultwarden-postgres` (password only for this consumer) |
| Shared PostgreSQL | `POSTGRES_PASSWORD_FILE` | `postgres-admin` |
| Nextcloud | `POSTGRES_PASSWORD_FILE` | `nextcloud-postgres` |
| Nextcloud | `REDIS_HOST_PASSWORD_FILE` | `nextcloud-valkey` |
| Nextcloud | `SMTP_PASSWORD_FILE` | `nextcloud-smtp` |
| Paperless-ngx | `PAPERLESS_DBPASS_FILE` (generic `_FILE`) | `paperless-ngx-postgres` |
| Paperless-ngx | `PAPERLESS_REDIS_FILE` (generic `_FILE`, full URL) | `paperless-ngx-valkey` |
| Paperless-ngx | `PAPERLESS_SECRET_KEY_FILE` | `paperless-ngx-secret-key` |
| Grafana | `GF_SECURITY_ADMIN_PASSWORD__FILE` | `grafana-admin` |
| Grafana | `GF_SECURITY_SECRET_KEY__FILE` | `grafana-secret-key` |
| Alertmanager | `smtp_auth_password_file`, `bot_token_file`, `chat_id_file` | `alertmanager-smtp`, `telegram-bot`, `telegram-chat` |
| Technitium (rootful) | `DNS_SERVER_ADMIN_PASSWORD_FILE` | `technitium-admin` |

The Vaultwarden password value and the Vaultwarden `DATABASE_URL` must not be the
same secret content unless intentionally derived; `DATABASE_URL` contains the
PostgreSQL password, so the secret content is a URL, not a bare password.
Wrapping the URL means the DB password is not reused as a standalone secret.

**Unsupported `_FILE` is not emulated by guessing.** If an upstream version
drops a `_FILE` variable, the fallback is a mounted secret at a path the
application already supports, or `type=env` with the limitation documented.

---

## 5. PostgreSQL

### 5.1 Topology

```text
podman user                              vaultwarden user
postgres.service                         vaultwarden-postgres.service
├─ database nextcloud  role nextcloud    └─ database vaultwarden role vaultwarden
├─ database paperless  role paperless
└─ superuser postgres (secret only)
```

- One shared instance for `podman` applications; one isolated instance for
  Vaultwarden. They never share a cluster, data directory, secret or network.
- Each application has its own database, role and password.
- No application uses the superuser or owns another application's database.
- The major version is chosen once (C6): the newest stable major supported by
  Nextcloud, Paperless-ngx **and** Vaultwarden at deployment time. As of the
  verification date, PostgreSQL 18 satisfies the documented Nextcloud and
  Paperless support ranges and Vaultwarden publishes no upper bound
  (`verification.md`); the value must be re-checked on deployment day and
  recorded, never assumed permanent.
- Major upgrades are a separate maintenance task (`maintenance.md` §6); they
  never happen through a tag change.

### 5.2 Directory and unit

```text
/sda/appdata/postgres/data        # cluster, mapped 999:999
/sda/appdata/postgres/dumps       # logical dumps for Restic staging
/sda/appdata/postgres/provision.sql
```

```ini
# postgres.container (owner: podman)
[Unit]
Description=postgres (shared PostgreSQL cluster for Nextcloud and Paperless)
Wants=network-online.target
After=network-online.target backend-network.service
RequiresMountsFor=/sda/appdata/postgres

[Container]
ContainerName=postgres
Image=postgres:${POSTGRES_TAG}
Network=backend-network
PublishPort=          # intentionally empty: no host port
Volume=/sda/appdata/postgres/data:/var/lib/postgresql/data:rw
Volume=/sda/appdata/postgres/provision.sql:/docker-entrypoint-initdb.d/10-provision.sql:ro
Secret=postgres-admin,type=mount,target=/run/secrets/postgres-admin
Secret=nextcloud-postgres,type=mount,target=/run/secrets/nextcloud-postgres
Secret=paperless-ngx-postgres,type=mount,target=/run/secrets/paperless-ngx-postgres
Environment=POSTGRES_DB=postgres
Environment=POSTGRES_USER=postgres
Environment=POSTGRES_PASSWORD_FILE=/run/secrets/postgres-admin
Environment=POSTGRES_INITDB_ARGS=--encoding=UTF8 --locale=C.UTF-8
Environment=PGDATA=/var/lib/postgresql/data/pgdata
HealthCmd=pg_isready -U postgres -d postgres
HealthInterval=15s
HealthRetries=5
HealthStartPeriod=60s
HealthOnFailure=restart
LogDriver=journald
LogOpt=tag=postgres

[Service]
Restart=always
MemoryMax=768M
MemoryHigh=700M
PidsLimit=256
CPUQuota=100%

[Install]
WantedBy=default.target
```

`POSTGRES_INITDB_ARGS` locale must be verified against the chosen image: `C.UTF-8`
requires image support. If unavailable, use the image's documented default and
record the choice. `PGDATA` is a subdirectory so the mount root stays clean.

The `--locale`/collation must be compatible with Nextcloud's UTF-8 requirements;
verify with `SHOW lc_collate;` and an accented-name insert test.

### 5.3 Provisioning (idempotent, no secret in argv)

`provision.sql` runs only on first initialization, and the same statements can
be re-run by an operator:

```sql
-- Runs as the postgres superuser via local socket inside the container.
\set ON_ERROR_STOP on

SELECT format('CREATE ROLE nextcloud LOGIN PASSWORD %L', pg_read_file('/run/secrets/nextcloud-postgres'))
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'nextcloud')\gexec
SELECT 'CREATE DATABASE nextcloud OWNER nextcloud'
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'nextcloud')\gexec
REVOKE ALL ON DATABASE nextcloud FROM PUBLIC;
GRANT CONNECT ON DATABASE nextcloud TO nextcloud;

SELECT format('CREATE ROLE paperless LOGIN PASSWORD %L', pg_read_file('/run/secrets/paperless-ngx-postgres'))
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'paperless')\gexec
SELECT 'CREATE DATABASE paperless OWNER paperless'
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'paperless')\gexec
REVOKE ALL ON DATABASE paperless FROM PUBLIC;
GRANT CONNECT ON DATABASE paperless TO paperless;
```

`pg_read_file` reads the mounted secret inside the server process; the password
never appears in the SQL text, in a shell argument, or in the repository. If the
running PostgreSQL account cannot read the secret mount (permission denied),
stop and fix the secret mount mode — do not inline the password.

Vaultwarden's isolated cluster uses only the image's native
`POSTGRES_DB/POSTGRES_USER/POSTGRES_PASSWORD_FILE` provisioning; it needs no
extra script.

### 5.4 Verification

```bash
sudo -u podman podman exec postgres psql -U postgres -c '\du'
sudo -u podman podman exec postgres psql -U postgres -c '\l'
sudo -u podman podman exec -e PGPASSWORD= -it postgres \
  psql -U nextcloud -h 127.0.0.1 -d nextcloud -c 'select current_user, current_database()'
# Negative test: the app role must NOT be superuser and must NOT connect to the other DB.
sudo -u podman podman exec postgres psql -U postgres -c \
  "select rolname, rolsuper from pg_roles where rolname in ('nextcloud','paperless');"
```

No port is published, so `psql` from the host must fail.

---

## 6. Valkey

Two independent instances, never shared:

| Instance | Unit | Appdata | Secret | `maxmemory` |
|---|---|---|---|---|
| `nextcloud-cache` | `nextcloud-cache.service` | `/sda/appdata/nextcloud-cache` | `nextcloud-valkey` | 96 MB |
| `paperless-cache` | `paperless-cache.service` | `/sda/appdata/paperless-cache` | `paperless-ngx-valkey` | 96 MB |

Design:

- Authentication is mandatory (`requirepass`), even on an internal network.
- No host port is published.
- Persistence is chosen from the official persistence guidance: these are
  caches; `appendonly no` with a bounded `maxmemory-policy` is acceptable and
  avoids unnecessary writes. If Nextcloud's documented behavior needs
  persistence, enable `appendonly yes` + `appendfsync everysec` and document it.
- `maxmemory-policy allkeys-lru`; never `noeviction` for a cache with a hard
  memory limit (it turns into write errors).
- The password is read from a secret at container start into a `0600` runtime
  config inside the container, so it does not appear in `valkey-server` argv:

```sh
#!/bin/sh
# /usr/local/bin/valkey-start.sh (mounted read-only)
set -eu
conf=/tmp/valkey.conf
umask 077
{
  echo "bind 0.0.0.0"
  echo "protected-mode yes"
  echo "port 6379"
  echo "maxmemory ${VALKEY_MAXMEMORY}"
  echo "maxmemory-policy allkeys-lru"
  echo "appendonly no"
  echo "save \"\""
  printf 'requirepass %s\n' "$(cat /run/secrets/${VALKEY_SECRET})"
} > "$conf"
exec valkey-server "$conf"
```

`Environment=` passes only non-secret values (`VALKEY_MAXMEMORY`,
`VALKEY_SECRET` is a name, not a value). `HealthCmd` uses `valkey-cli` with
`--no-auth-warning -a "$(cat /run/secrets/<name>)" ping`.

If the image's entrypoint does not exec a script as expected, set
`Entrypoint=/bin/sh` and `Exec=/usr/local/bin/valkey-start.sh`, and verify the
container command in `podman inspect`.

---

## 7. Application units (design decisions)

### 7.1 Vaultwarden

- Unit: `vaultwarden.service` (owner `vaultwarden`), network
  `vaultwarden-network`, database `vaultwarden-postgres` (same owner).
- Publish `127.0.0.1:18081:8080`; `ROCKET_PORT=8080`,
  `ROCKET_ADDRESS=0.0.0.0`.
- `DOMAIN=https://vaultwarden.${DOMAIN}`.
- `SIGNUPS_ALLOWED=false`, `INVITATIONS_ALLOWED=false`,
  `WEB_VAULT_ENABLED=true`.
- **No `ADMIN_TOKEN`, no `ADMIN_TOKEN_FILE`, no `admin_token` in
  `config.json`** → `/admin` disabled.
- SMTP via `SMTP_HOST=smtp.mx.cloudflare.net`, `SMTP_PORT=465`,
  `SMTP_SECURITY=force_tls`, `SMTP_USERNAME=api_token`,
  `SMTP_FROM=vaultwarden@notify.${DOMAIN}`,
  `SMTP_PASSWORD_FILE=/run/secrets/vaultwarden-smtp`.
- Health: `wget -qO- http://127.0.0.1:8080/alive` (verify the exact endpoint in
  the image; fall back to `/` if `/alive` is not present).
- First initialization follows the 7-step closed-registration procedure in
  `HANDOVER.md` §8.1; the unit must start with signups enabled, then be changed
  to disabled, then restarted and re-verified. This is a controlled exception
  and is recorded in `acceptance.md`.

### 7.2 Nextcloud

- Owner `podman`; network `backend-network`; peers `postgres`, `nextcloud-cache`.
- Image `nextcloud:${NEXTCLOUD_TAG}-apache`; publish
  `127.0.0.1:18082:80`.
- Volumes: `/sda/appdata/nextcloud/html:/var/www/html`,
  `/sda/data/nextcloud:/var/www/html/data` (user data separated from code and
  config).
- Env: `POSTGRES_HOST=postgres`, `POSTGRES_DB=nextcloud`,
  `POSTGRES_USER=nextcloud`, `POSTGRES_PASSWORD_FILE`,
  `REDIS_HOST=nextcloud-cache`, `REDIS_HOST_PASSWORD_FILE`,
  `NEXTCLOUD_TRUSTED_DOMAINS=nextcloud.${DOMAIN}`,
  `TRUSTED_PROXIES=${PROXY_TRUSTED_CIDR}` (observed, see `NETWORK.md` §5.3),
  `OVERWRITEHOST=nextcloud.${DOMAIN}`, `OVERWRITEPROTOCOL=https`,
  `OVERWRITECLIURL=https://nextcloud.${DOMAIN}`,
  `NEXTCLOUD_INIT_HTACCESS=true`, `APACHE_DISABLE_REWRITE_IP=1`,
  `SMTP_HOST=smtp.mx.cloudflare.net`, `SMTP_PORT=465`, `SMTP_SECURE=ssl`,
  `SMTP_AUTHTYPE=LOGIN`, `SMTP_NAME=api_token`,
  `SMTP_PASSWORD_FILE=/run/secrets/nextcloud-smtp`,
  `MAIL_FROM_ADDRESS=nextcloud@notify.${DOMAIN}`,
  `MAIL_DOMAIN=${DOMAIN}`.
- User data is **not** writable by any other service; backup includes both
  volumes.
- `NEXTCLOUD_TRUSTED_DOMAINS` is a space-separated list; no wildcard.
- Env vars apply at installation; later changes require `occ` (record them in
  `maintenance.md`).
- **Public** through the Tunnel without Cloudflare Access (C1); the same Caddy
  site serves LAN/Tailscale clients.

### 7.3 BentoPDF

- Image `bentopdf/bentopdf-simple:${BENTOPDF_TAG}` (self-hosted "simple"
  build; official docs also publish `ghcr.io/alam00000/bentopdf-simple`). Port
  **8080**; stateless; optional `config.json` only.
- Publish `127.0.0.1:18083:8080`; no volume is required to boot. The appdata
  directory `/sda/appdata/bentopdf` is reserved for an optional config mount.
- Public route via Tunnel + **Cloudflare Access**; LAN/Tailscale direct.
- Caddy must preserve/add `Cross-Origin-Opener-Policy: same-origin` and
  `Cross-Origin-Embedder-Policy: require-corp` (Office conversion / SharedArrayBuffer).
- Rate limiting and request limits: `NETWORK.md` §9.3 (Pending).
- No database unless the official version requires it.
- No host network, no capabilities; memory 256 MB / pids 128.

### 7.4 Jellyfin

- Owner `podman`; publish `127.0.0.1:18096:8096`.
- Volumes: `/sda/appdata/jellyfin/config:/config`,
  `/sda/appdata/jellyfin/cache:/cache`,
  `/sda/data/jellyfin:/media:ro` (read-only protects user files).
- Direct play only; no GPU device mapping, no `/dev/dri`, no NVIDIA runtime.
- No transcoding configuration; the future chapter in `maintenance.md` §9 is
  documentation only.
- Do not hardcode `/dev/sd*`; media root is a mount point and a variable.

### 7.5 Paperless-ngx

- Owner `podman`; network `backend-network`; peers `postgres`,
  `paperless-cache`.
- Publish `127.0.0.1:18000:8000`.
- Volumes: `/sda/appdata/paperless-ngx/data:/usr/src/paperless/data`,
  `/sda/data/paperless-ngx/media:/usr/src/paperless/media`,
  `/sda/data/paperless-ngx/consume:/usr/src/paperless/consume`,
  `/sda/data/paperless-ngx/export:/usr/src/paperless/export`.
- Env: `PAPERLESS_DBENGINE=postgresql`, `PAPERLESS_DBHOST=postgres`,
  `PAPERLESS_DBPORT=5432`, `PAPERLESS_DBNAME=paperless`,
  `PAPERLESS_DBUSER=paperless`, `PAPERLESS_DBPASS_FILE`,
  `PAPERLESS_REDIS_FILE` (full `redis://` URL with password),
  `PAPERLESS_SECRET_KEY_FILE`, `PAPERLESS_URL=https://paperless.${DOMAIN}`,
  `PAPERLESS_TRUSTED_PROXIES=${PROXY_TRUSTED_CIDR}`,
  `PAPERLESS_OCR_LANGUAGES=chi_sim eng`,
  `PAPERLESS_OCR_LANGUAGE=eng+chi_sim`,
  `PAPERLESS_TASK_WORKERS=1`, `PAPERLESS_THREADS_PER_WORKER=1`,
  `PAPERLESS_TIKA_ENABLED=false`, `PAPERLESS_TIKA_GOTENBERG_ENDPOINT=` (empty),
  `USERMAP_UID=${PAPERLESS_UID}`, `USERMAP_GID=${PAPERLESS_GID}`,
  `PAPERLESS_TIME_ZONE=${TIMEZONE}`.
- `PAPERLESS_OCR_LANGUAGES` installs extra language packs; the Chinese package
  availability in the pinned image must be verified. If unavailable, OCR cannot
  be claimed as "supported" — record the gap.
- OCR concurrency is limited by one task worker and one thread; do not raise it
  without measuring RAM.
- Tika/Gotenberg units exist in `configs/quadlet/podman/` but are **not enabled**
  and not referenced by the app unit; the enable/disable steps are in
  `maintenance.md`.
- Admin account is created by the user through the first-run flow (or
  `PAPERLESS_ADMIN_*` from user-provided secrets); never a random password the
  user cannot recover.

### 7.6 Technitium (rootful)

- Only rootful container. Reason: DNS on port 53 with a stable system service
  and the project's official deployment model; it does not need host
  capabilities beyond binding 53.
- Unit `/etc/containers/systemd/technitium.container`, `WantedBy=multi-user.target`.
- Volumes: `/sda/appdata/technitium/config:/etc/dns`,
  `/sda/appdata/technitium/logs:/var/log/technitium/dns`.
- Ports: `${LAN_SERVER_IP}:53:53/udp`, `${LAN_SERVER_IP}:53:53/tcp`,
  `${TAILSCALE_SERVER_IP}:53:53/udp`, `${TAILSCALE_SERVER_IP}:53:53/tcp`,
  `127.0.0.1:15380:5380`.
- `DNS_SERVER_ADMIN_PASSWORD_FILE=/run/secrets/technitium-admin` (read only on
  first start; changing it later requires the UI).
- No DHCP ports, no host network, no public route.
- Check for a conflict with `systemd-resolved`'s stub listener (127.0.0.53:53)
  — it does not conflict with a LAN/Tailscale-address bind, but verify.
- Health: `wget -qO- http://127.0.0.1:5380/` or `dig @${LAN_SERVER_IP} localhost`.

### 7.7 Monitoring containers

- Prometheus, Grafana, Alertmanager and postgres_exporter:
  `Network=monitoring-network` (C8); see `NETWORK.md` §8 and `monitoring.md`.
- Grafana: `127.0.0.1:13000` published for Caddy; Prometheus
  `127.0.0.1:19090` and Alertmanager `127.0.0.1:19093` loopback-published only
  for SSH-tunnel debugging.
- Native exporters listen on `${LAN_SERVER_IP}` with firewalld restricted to
  `${MONITORING_SUBNET}`.
- Prometheus/Alertmanager: no Caddy route.

### 7.8 ntfy (disabled by default)

- Complete unit, data dir, secret, auth, topic ACL, webhook config retained.
- Not started, not added to Alertmanager initially.
- Enabling it adds a container and a network path; steps and rollback are in
  `monitoring.md` §9.

---

## 8. Container startup and shutdown

1. `/sda` mounts (fstab) before any unit with `RequiresMountsFor`.
2. User managers start with linger; Quadlet generator creates units at boot.
3. `postgres` and the Valkey units start first.
4. Applications start; a crash-looping app must not take down the database
   (`Requires=postgres` means "stop with the database", not "restart the
   database").
5. Native edge units start independently; Caddy does not require application
   units, and cloudflared requires only Caddy.
6. Exporters, then Prometheus, Alertmanager, Grafana.
7. Restic timers are independent of the above and must fail safely.

Shutdown order is the reverse via systemd; databases get `TimeoutStopSec` long
enough for a clean shutdown (PostgreSQL `-m fast` behavior). Verify with a
reboot test in Phase 9.

---

## 9. Resource plan

| Unit | `MemoryMax` | `MemoryHigh` | `PidsLimit` | `CPUQuota` |
|---|---:|---:|---:|---:|
| `postgres` | 768M | 700M | 256 | 100% |
| `vaultwarden-postgres` | 256M | 224M | 128 | 100% |
| `nextcloud-cache` | 128M | 112M | 64 | 50% |
| `paperless-cache` | 128M | 112M | 64 | 50% |
| `nextcloud` | 1024M | 900M | 512 | 150% |
| `paperless-ngx` | 1024M | 900M | 512 | 150% |
| `jellyfin` | 1024M | 900M | 512 | 150% |
| `vaultwarden` | 256M | 224M | 256 | 100% |
| `bentopdf` | 256M | 224M | 128 | 50% |
| `technitium` | 256M | 224M | 128 | 50% |
| `prometheus` | 768M | 700M | 256 | 100% |
| `grafana` | 256M | 224M | 256 | 50% |
| `alertmanager` | 128M | 112M | 128 | 50% |
| `ntfy` (disabled) | 128M | 112M | 128 | 50% |

Also:

- journald: `SystemMaxUse=1G`, `RuntimeMaxUse=256M`, `MaxRetentionSec=30day`,
  `Compress=yes` (see `config/journalled` template).
- Prometheus: `--storage.tsdb.retention.time=90d`,
  `--storage.tsdb.retention.size=15GB` (both).
- PostgreSQL: `shared_buffers=256MB`, `work_mem=8MB`,
  `maintenance_work_mem=64MB`, `max_connections=60` for the shared instance;
  smaller values for the Vaultwarden instance.
- Valkey: `maxmemory 96mb` + `allkeys-lru`.
- Jellyfin: no hardware transcoding, no GPU; direct play.
- `ntfy`, Tika, Gotenberg: disabled, zero initial cost.

The limits sum above physical RAM on purpose (ceilings, not reservations). The
acceptance phase replaces this table with measured values and checks PSI/memory
pressure under a realistic load. **Do not claim the plan is sufficient without
measurement.**

---

## 10. Logging

- All containers: `LogDriver=journald`, `LogOpt=tag=<service>`.
- `journalctl --user-unit <unit> -b` for rootless, `journalctl -u <unit>` for
  rootful.
- Never log secrets: check `Environment=` and application debug flags.
- Log growth is bounded by journald limits; no container writes unbounded files
  into `/sda` except application logs that are part of the data and are rotated
  by the application or excluded from the backup (documented per service).
- Access logs for Caddy are JSON in journald (no cookie/authorization headers).

---

## 11. Per-service acceptance checklist

### Vaultwarden

- [ ] Login works; Web Vault loads; `/admin` returns 404/blocked.
- [ ] `config.json` has no `admin_token`; no `ADMIN_TOKEN` in the unit.
- [ ] Signups disabled; a second registration attempt fails.
- [ ] Email test arrives via Cloudflare Email Sending.
- [ ] Data survives restart; DB is the isolated instance.
- [ ] Not reachable from the Internet.

### Nextcloud

- [ ] Installation completes against PostgreSQL; no SQLite artifacts.
- [ ] Login works; trusted domain only; HTTPS URLs generated.
- [ ] Cache is used (Redis/Valkey reachable; admin overview no cache error).
- [ ] File upload/download works; data in `/sda/data/nextcloud`.
- [ ] SMTP test email arrives.
- [ ] Restart preserves files and config.
- [ ] No public route by default (C1).

### BentoPDF

- [ ] Image/tag/port verified from official source.
- [ ] LAN and Tailscale access work.
- [ ] Public access is blocked without an Access session.
- [ ] Upload/processing works within limits; memory stays under limit.
- [ ] Rate-limit decision recorded.

### Jellyfin

- [ ] Setup wizard completes; library points at `/media` read-only.
- [ ] Direct play works on a client.
- [ ] No GPU/transcoding device; no hardware acceleration enabled.
- [ ] Restart preserves config; media untouched.
- [ ] Not public.

### Paperless-ngx

- [ ] Login works; DB is PostgreSQL; cache is its own Valkey.
- [ ] Chinese + English OCR tested on a real document.
- [ ] Tika/Gotenberg units are disabled.
- [ ] Consume/media/export paths map to `/sda/data/paperless-ngx`.
- [ ] Restart preserves documents and the search index.
- [ ] SMTP test email arrives.

### Technitium

- [ ] DNS answers on LAN IP and Tailscale IP; no public listener.
- [ ] Admin UI only on 127.0.0.1:15380 behind Caddy.
- [ ] Zone data persists across restart.
- [ ] DHCP untouched.
- [ ] No conflict with the system stub resolver.

---

## 12. Useful verification commands

```bash
# Rootless
sudo -u podman systemctl --user list-units --type=service
sudo -u podman systemctl --user status nextcloud --no-pager
sudo -u podman podman inspect nextcloud --format '{{.Config.Image}} {{.HostConfig.Memory}} {{.HostConfig.PidsLimit}}'
sudo -u podman journalctl --user-unit nextcloud -b --no-pager | tail -50

# Rootful
sudo systemctl status technitium --no-pager
sudo podman inspect technitium --format '{{.Config.Image}} {{.HostConfig.NetworkMode}}'

# Generated units and dependencies
systemctl --user cat nextcloud.service
systemctl --user list-dependencies nextcloud.service
systemd-analyze verify /run/user/${PODMAN_UID}/systemd/generator/nextcloud.service 2>/dev/null || true

# Secrets present, never printed
sudo -u podman podman secret ls
sudo -u podman podman inspect nextcloud --format '{{json .Config.Secrets}}'
```

`systemctl --user cat` shows the generated unit; it is the authoritative check of
what Quadlet produced.
