# Monitoring and Alerting

> **Status:** exporter/target design and notification routing are **Confirmed**;
> thresholds are **Advice** until tuned against real measurements; several
> metric names and the podman-exporter mode are **Pending** (see `verification.md`
> U8/U9 and the notes in each rule file).
> **Golden rule:** monitoring never sits in the request path and never modifies
> the systems it watches.

---

## 1. Architecture

```text
native exporters (${LAN_SERVER_IP}, firewalled)   monitoring-network (${MONITORING_SUBNET})
node 9100 · blackbox 9115 · systemd 9558          ┌─ Grafana :3000 ──▶ 127.0.0.1:13000 ─▶ Caddy
smartctl 9633 · podman 9882                       │
        │                                         ├─ Prometheus :9090 ──▶ 127.0.0.1:19090 (debug)
        └──────────── scrape ────────────────────▶┤        │ rules
                                                  │        ▼
                                                  └─ Alertmanager :9093 ─▶ 127.0.0.1:19093 (debug)
postgres_exporter :9187 (backend + monitoring)             │
                                                  ┌────────┴────────┐
                                                  ▼                 ▼
                                           Email (Cloudflare)  Telegram Bot
```

- The native exporters listen on `${LAN_SERVER_IP}` but firewalld allows only
  `${MONITORING_SUBNET}` to their ports. Prometheus, Grafana, Alertmanager and
  postgres_exporter are on `monitoring-network`.
- Grafana is the only monitoring UI exposed, through Caddy, on LAN/Tailscale.
  Prometheus and Alertmanager are reached through an SSH tunnel via their
  loopback-published ports.
- No public route exists for any monitoring component.

---

## 2. Targets

| Job | Target | Account | Listener | Data source | Privilege | Risk / notes |
|---|---|---|---|---|---|---|
| `node` | node_exporter | `node_exporter` | `${LAN_SERVER_IP}:9100` | `/proc`, `/sys`, textfile dir | unprivileged, `cap_dac_read_search` not required | allowed only from `${MONITORING_SUBNET}`; textfile collector writes `*.prom` |
| `blackbox-http` | blackbox_exporter | `blackbox_exporter` | `${LAN_SERVER_IP}:9115` | active probes | `CAP_NET_RAW` only for ICMP | probes generate traffic; keep intervals sane |
| `blackbox-tls` | same | same | same | TLS handshake | none beyond above | certificate expiry |
| `systemd` | systemd_exporter | `systemd_exporter` | `${LAN_SERVER_IP}:9558` | D-Bus | read-only D-Bus access | unit state, restart count |
| `smartctl` | smartctl_exporter | root service | `${LAN_SERVER_IP}:9633` | `smartctl` on `/dev/sda`, `/dev/sdb` | root or `CAP_SYS_RAWIO` | raw disk access; no write |
| `podman` | podman_exporter | `podman` (pending) | `${LAN_SERVER_IP}:9882` | Podman API/libpod | access to `podman`'s socket | **full API capability**; Pending |
| `postgres` | postgres_exporter (container; `backend-network` + `monitoring-network`) | `podman` user | `postgres-exporter:9187` | SQL to the shared cluster | dedicated read-only `monitoring` role | no host port; DB publishes no port |
| `caddy` | blackbox probe to each site + systemd_exporter | — | — | HTTPS probe | none | no Caddy admin metrics dependency |
| `cloudflared` | systemd_exporter + HTTP probe | — | — | unit + edge | none | tunnel health visible via public probe |
| `backup` | node_exporter textfile | `node_exporter` | `${LAN_SERVER_IP}:9100` | files written by the backup script | write access to textfile dir only | atomic `mv` required |

Exporter unit hardening (all):

- dedicated system user, `NoNewPrivileges=yes`, `ProtectSystem=strict`,
  `ProtectHome=yes`, `PrivateTmp=yes`;
- `RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX`;
- `MemoryMax=` between 64 and 128 MB, `CPUQuota=25%`;
- bind explicitly to `${LAN_SERVER_IP}`, never `0.0.0.0`; firewalld restricts
  the port to `${MONITORING_SUBNET}`;
- no shell; read-only filesystem where possible;
- `Restart=on-failure`.

postgres_exporter has no official superuser need: create a `monitoring` role
with `pg_monitor` membership, `CONNECT` only, and a secret; do **not** use the
application or superuser account.

---

## 3. Prometheus

### 3.1 Configuration shape

`/sda/appdata/prometheus/config/prometheus.yml` (source in
`configs/prometheus/prometheus.yml`):

```yaml
global:
  scrape_interval: 30s
  scrape_timeout: 10s
  evaluation_interval: 30s
  external_labels:
    host: homelab

rule_files:
  - /etc/prometheus/rules/*.yml

alerting:
  alertmanagers:
    - static_configs:
        - targets: ["alertmanager:9093"]

scrape_configs:
  - job_name: node
    static_configs:
      - targets: ["${LAN_SERVER_IP}:9100"]
  # blackbox, systemd, smartctl, podman, postgres, caddy/tunnel probes ...
```

- The job name `node` is required by official dashboard 1860.
- Rule files are split by domain and **must not** use an `-alerts` suffix:
  `host.yml`, `storage.yml`, `container.yml`, `database.yml`, `network.yml`,
  `backup.yml`, `certificate.yml`, `systemd.yml`.
- The config is rendered from templates; secrets never appear in it.
- Reload: `curl -X POST http://127.0.0.1:19090/-/reload` (requires
  `--web.enable-lifecycle`); validate first with `promtool`.

### 3.2 Retention and sizing

```text
--storage.tsdb.retention.time=90d
--storage.tsdb.retention.size=15GB
--storage.tsdb.wal-compression
--web.listen-address=0.0.0.0:9090
```

Both limits are mandatory on an 8 GB machine with a 480 GB data disk: time
retention can otherwise grow without bound on a busy series set, and size
retention alone can delete data unexpectedly early. 15 GB is an **initial
cap**, tuned after measuring actual growth; it must never make `/sda` cross the
20 % free-space warning.

### 3.3 Validation

```bash
promtool check config /sda/appdata/prometheus/config/prometheus.yml
promtool check rules /sda/appdata/prometheus/config/rules/*.yml
curl -s http://127.0.0.1:19090/-/ready
curl -s http://127.0.0.1:19090/api/v1/targets | jq '.data.activeTargets[] | {scrapeUrl, health}'
```

---

## 4. Alert rules (thresholds are initial Advice)

| Group | Alert | Expression (initial) | For | Severity |
|---|---|---|---|---|
| host | `HostDown` | `up{job="node"} == 0` | 2m | critical |
| host | `HighCpuPressure` | `rate(node_pressure_cpu_waiting_seconds_total[5m]) > 0.3` | 10m | warning |
| host | `HighMemoryPressure` | `node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes < 0.10` | 5m | critical |
| host | `HighLoad` | `node_load5 > 4` (tune to cores) | 15m | warning |
| storage | `DiskSpaceLow` | `node_filesystem_avail_bytes{mountpoint="/sda"} / node_filesystem_size_bytes < 0.15` | 10m | warning |
| storage | `DiskSpaceCritical` | same `< 0.07` | 5m | critical |
| storage | `InodeSpaceLow` | `node_filesystem_files_free / node_filesystem_files < 0.10` | 10m | warning |
| storage | `DiskWillFillIn7d` | `predict_linear(node_filesystem_avail_bytes{mountpoint="/sda"}[6h], 7*24*3600) < 0` | 30m | warning |
| storage | `SmartStatusFailure` | `smartctl_device_smart_status != 1` (confirm semantics at deploy) | 5m | critical |
| storage | `DiskTemperatureHigh` | `max by (device) (smartctl_device_temperature) > 55` | 15m | warning |
| host | `SensorTemperatureHigh` | `node_hwmon_temp_celsius > 80` | 10m | warning |
| container | `ContainerNotRunning` | `podman_container_status{state!="running"} > 0` (metric name confirm) | 5m | critical |
| container | `ContainerRestarting` | `increase(podman_container_start_time_seconds[15m]) > 2` (confirm) | 0m | warning |
| database | `PostgresDown` | `pg_up == 0` | 2m | critical |
| database | `PostgresConnectionsHigh` | `sum(pg_stat_database_numbackends) > 50` | 10m | warning |
| database | `PostgresDatabaseLarge` | `pg_database_size_bytes > 20e9` | 1h | warning |
| dns | `DnsProbeFailing` | `probe_success{job="blackbox-dns"} == 0` | 5m | critical |
| network | `CaddyProbeFailing` | `probe_success{job="blackbox-http", instance=~".*"};` filter to app hostnames | 5m | critical |
| network | `TunnelDown` | `systemd_unit_state{name="cloudflared.service"} != 1` | 5m | critical |
| backup | `BackupMissed` | `time() - homelab_backup_last_success_timestamp_seconds > 8*24*3600` | 1h | critical |
| backup | `BackupFailed` | `homelab_backup_exit_code != 0` | 5m | critical |
| systemd | `UnitFailed` | `systemd_unit_state{state="failed"} == 1` (filter critical units) | 5m | critical |
| certificate | `CertificateExpiring` | `probe_ssl_earliest_cert_expiry - time() < 14*24*3600` | 1h | warning |
| certificate | `CertificateExpiringSoon` | same `< 72*3600` | 15m | critical |

Every exporter/rule file carries a header:

```yaml
# Metric names are verified against the deployed exporter's /metrics endpoint
# before this file is enabled. See docs/verification.md (U9/U17).
```

Info-level findings are recorded as log lines or annotations, not notified.

---

## 5. Alertmanager

### 5.1 Routing (matches the confirmed levels)

```yaml
route:
  receiver: email-telegram
  group_by: [alertname, severity, instance]
  group_wait: 30s
  group_interval: 5m
  repeat_interval: 6h
  routes:
    - matchers: ['severity="critical"']
      receiver: email-telegram
      group_wait: 30s
      repeat_interval: 1h
    - matchers: ['severity="warning"']
      receiver: email-telegram
      group_wait: 30s
      repeat_interval: 6h
    - matchers: ['severity="info"']
      receiver: "null"
```

- `group_wait: 30s` = first notification delay for both Critical and Warning.
- `repeat_interval`: Critical 1 h, Warning 6 h.
- Info goes to a `null` receiver (no email, no Telegram) — it is still visible in
  Prometheus/Alertmanager and in logs.
- Resolved notifications are sent by `send_resolved: true` and are not repeated
  (the alert disappears; Alertmanager does not resend a resolved notification).
  Grouping means a recovery is sent per group.
- `group_by` includes `severity` and `instance` so unrelated hosts/alerts do not
  collapse into one message.

### 5.2 Inhibition

```yaml
inhibit_rules:
  - source_matchers: ['severity="critical"']
    target_matchers: ['severity="warning"']
    equal: [alertname, instance]
  - source_matchers: ['alertname="DiskSpaceCritical"']
    target_matchers: ['alertname="DiskSpaceLow"']
    equal: [instance, mountpoint]
```

This prevents a warning storm while a critical condition is active and suppresses
the matching low-severity disk warning.

### 5.3 Receivers

Email (Cloudflare Email Sending):

```yaml
receivers:
  - name: email-telegram
    email_configs:
      - to: ${ALERT_EMAIL}
        from: alerts@${NOTIFY_DOMAIN}
        smarthost: smtp.mx.cloudflare.net:465
        auth_username: api_token
        auth_password_file: /run/secrets/alertmanager-smtp
        require_tls: true
        send_resolved: true
    telegram_configs:
      - bot_token_file: /run/secrets/telegram-bot
        chat_id_file: /run/secrets/telegram-chat
        parse_mode: HTML
        send_resolved: true
  - name: "null"
```

Notes:

- `auth_password_file` / `bot_token_file` / `chat_id_file` are preferred over
  inline values; they are mounted as Podman secrets.
- `require_tls: true` with port 465: Alertmanager's `require_tls` is about
  STARTTLS/plaintext handling; the connection uses implicit TLS on 465. Verify
  the actual TLS behavior with a test message; if the pinned Alertmanager
  version mishandles implicit TLS, use its documented `tls_config` /
  `smtp_tls_config` and record the change — never disable TLS.
- Telegram `chat_id` is numeric; the file must contain only the number.

### 5.4 Validation and tests

```bash
amtool check-config /sda/appdata/alertmanager/alertmanager.yml
amtool alert add alertname=TestAlert severity=critical instance=homelab \
  --annotation=summary="manual test" \
  --alertmanager.url=http://127.0.0.1:19093
```

Acceptance requires the test alert to arrive in **both** channels, and a
resolution to arrive once. Remove the test alert afterwards.

### 5.5 Telegram bot setup (no secret in Git)

1. In Telegram, open **@BotFather**, send `/newbot`, choose a name and a
   username; copy the **bot token** once.
2. Open a chat with the new bot and send it a message (a bot cannot message a
   user who has never started it).
3. Obtain the numeric **chat ID** from
   `https://api.telegram.org/bot<TOKEN>/getUpdates` (the `chat.id` field) or
   from a trusted chat-ID helper bot. Do not paste the token into a browser
   shared with others.
4. Store both values as Podman secrets on the `podman` account:
   `telegram-bot` and `telegram-chat` (the chat secret must contain only the
   number).
5. Restart Alertmanager and send a test alert; confirm delivery.
6. Hand-copy the bot token and the bot username to the off-server credential
   custody record.

Rotating the token means deleting/recreating `telegram-bot` and restarting
Alertmanager; the chat ID does not change.

---

## 6. Grafana

- Datasource: Prometheus at `http://prometheus:9090` (same network).
- Provisioning: `configs/grafana/provisioning/` → `/etc/grafana/provisioning/`.
- Dashboards: `configs/grafana/dashboards/`.
- Admin password: `GF_SECURITY_ADMIN_PASSWORD__FILE` from the `grafana-admin`
  secret (user-chosen); anonymous access disabled; no public route.
- Data: `/sda/appdata/grafana/data` (backed up: dashboards/users/datasource
  metadata are reproducible from provisioning, but the database is included in
  the backup for safety).

Dashboard inventory and dependencies:

| Dashboard | Source | Datasource | Exporter dependency |
|---|---|---|---|
| HomeLab Overview (bundled) | `configs/grafana/dashboards/homelab-overview.json` | Prometheus | node, blackbox, textfile backup metrics, systemd |
| Node Exporter Full | https://grafana.com/grafana/dashboards/1860 | Prometheus | node_exporter, job name `node` |
| PostgreSQL (community) | https://grafana.com/grafana/dashboards/ (choose a dashboard compatible with the pinned postgres_exporter) | Prometheus | postgres_exporter |
| Blackbox Exporter (community) | Grafana.com (choose one for the pinned version) | Prometheus | blackbox_exporter |

Rules for dashboards:

- Every dashboard states its datasource and required exporter/job names.
- Official community dashboards are imported and **exported to JSON** into
  `configs/grafana/dashboards/`; the ID alone is not considered immutable.
- A dashboard that depends on a disabled exporter (podman-exporter, ntfy) is
  marked as such and must not be used as an acceptance signal.

---

## 7. Alerting acceptance tests

1. Stop a noncritical test unit (e.g. a temporary `sleep` service); confirm
   `UnitFailed` (if configured for that unit) or use `amtool alert add`.
2. Confirm email and Telegram delivery for Critical.
3. Confirm the same for Warning.
4. Resolve the alert; confirm one recovery per channel.
5. Emit an Info alert; confirm no notification and that it is still queryable.
6. Check grouping: two alerts with the same name/instance do not duplicate.
7. Check inhibition: a critical suppresses the matching warning.
8. Verify repeat interval in staging (or by config review + `amtool` output);
   do not wait an hour in production.

---

## 8. Email setup (Cloudflare Email Service, preferred)

### 8.1 Dashboard procedure

1. Log in to Cloudflare Dashboard.
2. Go to **Compute**.
3. Open **Email Service**.
4. Open **Email Sending**.
5. **Onboard Domain**.
6. Select the sending domain (`notify.${DOMAIN}` if the zone supports subdomain
   onboarding; otherwise the apex domain allowed by the Dashboard).
7. Review existing DNS records.
8. Add the records the Dashboard requires: MX on `cf-bounce.<domain>` →
   `route1/route2/route3.mx.cloudflare.net`, SPF TXT on `cf-bounce.<domain>`,
   DKIM TXT on `cf-bounce._domainkey.<domain>`.
9. Check DMARC: if `_dmarc.<domain>` exists, **do not overwrite it**; the
   Dashboard only creates one when none exists.
10. Verify the domain status in the Dashboard.
11. Create an **Email Sending** API token with permission **Email Sending: Edit**
    (a dedicated token; never reuse the DNS API token).
12. Configure SMTP in each application as shown below.
13. Send a real test message from every sender: Vaultwarden, Nextcloud,
    Paperless, Alertmanager.

Sender identities:

| Service | From |
|---|---|
| Vaultwarden | `vaultwarden@notify.${DOMAIN}` |
| Nextcloud | `nextcloud@notify.${DOMAIN}` |
| Paperless-ngx | `paperless@notify.${DOMAIN}` |
| Alertmanager | `alerts@notify.${DOMAIN}` |

SMTP parameters (all services):

| Parameter | Value |
|---|---|
| Host | `smtp.mx.cloudflare.net` |
| Port | `465` |
| Security | implicit TLS |
| Username | `api_token` |
| Password | the Email Sending API token |
| Auth | PLAIN/LOGIN (per application support) |

Port 587/STARTTLS is **not** an acceptable substitute. Email Sending is a
**Beta** service; the free plan sends only to verified destination addresses.
Record the plan limits and the Beta risk in `acceptance.md`.

### 8.2 Outlook legacy SMTP (historical fallback, retained)

The baseline requires retaining the user's previously working,
classic-credential Outlook.com SMTP configuration as a fallback. It is
documented here and **must not be deleted** merely because current Microsoft
documentation prefers OAuth2:

| Parameter | Value |
|---|---|
| Host | `smtp-mail.outlook.com` (verify the current value at deploy) |
| Port | `587` |
| Security | STARTTLS (`SMTP_SECURITY=starttls`) |
| Username | the user's full Outlook.com address |
| Password | the account's app/legacy credential as previously used |

Caveats (mandatory in any use of this fallback):

- it is a **historical configuration that worked for the user**, not a vendor
  guarantee;
- Microsoft may require OAuth2/Modern Auth now or later; classic SMTP may stop
  working without notice;
- a real test email must be sent before relying on it;
- if it fails, evaluate OAuth2-compatible sending; do not assume Vaultwarden
  supports OAuth2 — verify its SMTP auth mechanisms first;
- Cloudflare Email Sending remains the primary channel.

Switching a service to the fallback is a documented change with a rollback.

---

## 9. ntfy (retained, disabled)

The complete design is kept so it can be enabled without redesign:

| Item | Design |
|---|---|
| Unit | `ntfy.container` under `podman`, `127.0.0.1:18085` publish |
| Data | `/sda/appdata/ntfy` |
| Secret | `ntfy-auth` (user-chosen user/password pair or token) |
| Auth | `NTFY_AUTH_USERS`/ACL; no anonymous publish |
| Topic | one private topic, e.g. `homelab-alerts`, write restricted to Alertmanager |
| Android | ntfy app subscribes over Tailscale to `http://${TAILSCALE_SERVER_IP}:18085` |
| Alertmanager | `webhook_configs` with the topic URL and auth header (secret file) |
| Enabled by default | **no**; zero initial resource cost |

Enable steps (after approval):

1. Create `/sda/appdata/ntfy` and the `ntfy-auth` secret.
2. Install/start `ntfy.container`; verify the listener is loopback-only.
3. Add the webhook receiver to Alertmanager, pointing at the loopback URL, and
   reload; keep email/Telegram as the primary route.
4. Subscribe from the Android client over Tailscale; send a test notification.
5. Record the change; monitor memory.

Disable steps: remove the receiver and reload Alertmanager, stop/disable the
unit, keep the data dir for a rollback window.

Troubleshooting: `journalctl --user-unit ntfy`, `curl -u ... http://127.0.0.1:18085/v1/health`,
Tailscale route/ACL check.

---

## 10. Monitoring acceptance checklist

- [ ] Every exporter unit is active, hardened, bound to `${LAN_SERVER_IP}` and
      reachable only from `${MONITORING_SUBNET}`.
- [ ] `podman-exporter` is either restricted and working, or disabled with the
      alternative recorded (U9 / pending).
- [ ] node_exporter **does not** enable the systemd collector; textfile
      collector is enabled and the backup script writes `.prom` atomically.
- [ ] All targets `UP`; `promtool check config/rules` passes.
- [ ] All alert rule files load and have no `-alerts` suffix.
- [ ] `amtool check-config` passes; routes produce the intended severities.
- [ ] Critical and Warning delivered to email and Telegram; Info not delivered.
- [ ] Resolved delivered once per group.
- [ ] Inhibition verified.
- [ ] Certificate-expiry rule evaluates with the real certificate.
- [ ] Backup metrics exist after a backup run and are fresh.
- [ ] Grafana shows the provisioned datasource and dashboards; anonymous access
      is disabled.
- [ ] Memory/CPU measurements recorded and limits tuned; no OOM kill observed.
- [ ] ntfy is not running and is not referenced by Alertmanager.
