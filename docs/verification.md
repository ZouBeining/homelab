# Official-Source Verification Log

> **Verification date for this document set: 2026-12-06.**
> Facts were read from the vendors' official documentation/repositories, not
> from memory or third-party blogs. This log records **what was checked, for
> which version, and what remains unverified**. It must be refreshed on the
> deployment date; a fact verified here is not a permanent guarantee.
>
> **No configuration may be presented as verified unless it appears in this
> table with a source and a date.**

---

## 1. How to record a new verification

Append a row with:

| Field | Required content |
|---|---|
| Topic | one service/feature |
| Source | official URL (vendor docs, official repo, man page) |
| Version checked | exact release/tag or "current stable on date" |
| Checked on | ISO date |
| Conclusion used | the exact behavior relied on by the config |
| Residual risk | what could change / what is unverified |

If a page disappears or a version changes, the row is re-checked, not deleted.
Third-party examples are never used as a source of truth.

---

## 2. Operating system, runtime and Quadlet

| Topic | Source | Version (2026-12-06) | Conclusion used | Status |
|---|---|---|---|---|
| Quadlet search paths | https://docs.podman.io (podman-systemd.unit / quadlet) | current docs | rootless `~/.config/containers/systemd/`, rootful `/etc/containers/systemd/`; generator runs on boot and `daemon-reload` | verified |
| Unit naming | same | current | `<name>.container` → `<name>.service`; `systemctl enable` does not apply to generated units | verified |
| `[Install]` support | same | current | `WantedBy=` is honored by the generator; without it there is no autostart | verified |
| `[Container]` keys | same | current | `Image`, `ContainerName`, `PublishPort`, `Volume`, `Network`, `Secret`, `Environment`, `EnvironmentFile`, `User`, `Group`, `Entrypoint`, `Exec`, `HealthCmd*`, `AutoUpdate`, `LogDriver/LogOpt`, `AddCapability/DropCapability`, `ReadOnly`, `Notify`, `PodmanArgs`, `RunInit`, `Tmpfs`, `WorkingDir`, `PidsLimit`, `Memory` exist | verified |
| `MemoryReservation` | same | current | **not a Quadlet key**; not used. Resource limits use `Memory`/`PidsLimit` and `[Service] MemoryMax/MemoryHigh/CPUQuota` | verified |
| Dependency semantics | https://www.freedesktop.org/software/systemd/man/systemd.unit.html | current | `Wants` weak, `Requires` strong, `After` ordering only, `BindsTo` strongest; `Requires=` needs `After=` to block startup | verified |
| Rootless subuid/subgid | https://docs.podman.io (rootless.md) | current | `/etc/subuid` + `/etc/subgid`, `usermod --add-subuids/--add-subgids`, verify with `podman unshare cat /proc/self/uid_map` | verified |
| Podman secrets | https://docs.podman.io (podman-secret, podman-run) | current | `podman secret create NAME file|-`; Quadlet `Secret=NAME[,type=mount|env][,target=...]` | verified |
| Podman API security | https://docs.podman.io (security) | current | API grants full Podman capability and cannot be limited/audited by the API itself; do not expose over TCP; `:ro` socket mount is not an API restriction | verified |
| Query of per-user secret scope | docs | current | per-user store implied by the storage root; not explicitly documented → treat as verify-on-server | **unverified** |
| Arch package versions | https://archlinux.org/packages | 2026-12-06 | podman 6.2.1-1, caddy 2.11.7-1, prometheus 3.16.0-1, alertmanager 0.35.1-1, grafana 13.3.2-1, restic 0.20.0-1, ansible 15.1.0-1, firewalld 2.5.2-1, snapper 0.13.2-2, snap-pac 3.0.1-3, grub-btrfs 4.14-1 in `extra` | verified |
| Arch Caddy unit | Arch package | 2.11.7-1 | ships `caddy.service` with `User=caddy`, `AmbientCapabilities=CAP_NET_BIND_SERVICE`; our unit may replace it (C2) | verified |

**Risk:** Quadlet keys evolve; re-check `man podman-systemd.unit` on the installed
version before adding a key.

---

## 3. PostgreSQL

| Topic | Source | Version | Conclusion | Status |
|---|---|---|---|---|
| Supported majors | https://www.postgresql.org/support/versioning/ | 2026-12-06 | supported: 15, 16, 17, 18, 19; 19.0 released 2026-11-19; 14 EOL 2026-11-12 | verified |
| Nextcloud support | https://docs.nextcloud.com/server/stable/admin_manual/installation/system_requirements.html | Nextcloud 35 | PostgreSQL 14-18, 18 recommended | verified |
| Paperless support | https://docs.paperless-ngx.com/setup/ and official compose | current | minimum PostgreSQL 14; official compose pins `postgres:18` | verified |
| Vaultwarden support | https://github.com/dani-garcia/vaultwarden | current docs | no published PostgreSQL min/max; only `postgresql://` URL requirement | **unverified range** |
| Chosen version | user decision + support matrix | — | PostgreSQL **18.x** (user chose 18); pin the exact 18.x tag/digest and re-check support on deployment; do not change a running cluster's major via tag | decision (C6) |

**Risk:** Nextcloud 35's upper bound and Vaultwarden's behavior must be re-read
at deploy; a major upgrade is a separate maintenance task.

---

## 4. Vaultwarden

| Topic | Source | Conclusion | Status |
|---|---|---|---|
| Config variables | https://github.com/dani-garcia/vaultwarden `.env.template` + wiki | `DOMAIN`, `SIGNUPS_ALLOWED`, `INVITATIONS_ALLOWED`, `ADMIN_TOKEN`, `SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURITY`, `SMTP_FROM`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_AUTH_MECHANISM`, `DATABASE_URL`, `WEB_VAULT_ENABLED`, `ROCKET_PORT` | verified |
| Admin page | Vaultwarden wiki (Enabling admin page) | unset `ADMIN_TOKEN` (and no `admin_token` in config.json) disables `/admin` | verified |
| `_FILE` support | `src/util.rs` + wiki "Loading values from files" | **generic**: `*_FILE` is read for every config env var; `SMTP_PASSWORD_FILE`, `DATABASE_URL_FILE`, `ADMIN_TOKEN_FILE` work; `ROCKET_PORT_FILE` does not | verified |
| Image | wiki "Which container image to use" | `vaultwarden/server` (also ghcr/quay); tags `x.y.z`, `latest`, `latest-alpine` | verified |
| SMTP | same + Cloudflare docs | Cloudflare Email Sending: `smtp.mx.cloudflare.net:465`, implicit TLS (`SMTP_SECURITY=force_tls`), username `api_token` | verified |
| Postgres | image docs + official image | `postgres` image supports `POSTGRES_PASSWORD_FILE`; one DB/user at init | verified |

---

## 5. Nextcloud

| Topic | Source | Conclusion | Status |
|---|---|---|---|
| Image | https://github.com/nextcloud/docker | image `nextcloud`, tags `<version>-apache`/`-fpm` | verified |
| DB vars | same README | `POSTGRES_HOST`, `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD` (+`_FILE` for DB/USER/PASSWORD) | verified |
| Redis/Valkey vars | same | `REDIS_HOST`, `REDIS_HOST_PORT`, `REDIS_HOST_PASSWORD`, `REDIS_HOST_PASSWORD_FILE` | verified |
| Proxy/URL vars | same | `NEXTCLOUD_TRUSTED_DOMAINS`, `TRUSTED_PROXIES`, `OVERWRITEHOST`, `OVERWRITEPROTOCOL`, `OVERWRITECLIURL`, `FORWARDED_FOR_HEADERS` | verified |
| Apache rewrite | same | `APACHE_DISABLE_REWRITE_IP=1` (not `APACHE_DISABLE_REWRITE`) | verified |
| `_FILE` allow-list | same "Docker Secrets" | only DB, admin, Redis password, SMTP password and S3 keys; **no `POSTGRES_HOST_FILE`** | verified |
| Env persistence | same | env vars apply at install; changing them later does not rewrite `config.php` | verified |
| Reverse proxy | https://docs.nextcloud.com/server/stable/admin_manual/configuration_server/reverse_proxy_configuration.html | set `trusted_proxies` to the proxy only; `overwrite.cli.url`; `htaccess.RewriteBase`; run `maintenance:update:htaccess` | verified |
| SMTP | Cloudflare Email Service docs | host/port/username/implicit TLS as above; Nextcloud `SMTP_SECURE=ssl` | verified |
| Public publication | baseline conflict C1 + user decision | **published**, no Access (user, 2026-12-06) | resolved |

---

## 6. Paperless-ngx

| Topic | Source | Conclusion | Status |
|---|---|---|---|
| Image | https://docs.paperless-ngx.com/setup/ | `ghcr.io/paperless-ngx/paperless-ngx` (or Docker Hub mirror) | verified |
| DB vars | https://docs.paperless-ngx.com/configuration/ | `PAPERLESS_DBENGINE=postgresql`, `PAPERLESS_DBHOST`, `PAPERLESS_DBPORT`, `PAPERLESS_DBNAME`, `PAPERLESS_DBUSER`, `PAPERLESS_DBPASS` | verified |
| Redis | same | `PAPERLESS_REDIS`; Valkey supported (default in official compose) | verified |
| `_FILE` | setup docs | generic `_FILE` for config values, e.g. `PAPERLESS_DBPASS_FILE`, `PAPERLESS_SECRET_KEY_FILE`; `PAPERLESS_REDIS_FILE` follows the same mechanism (verify at deploy) | verified (generic) / verify exact Redis variable |
| Secret key | same | `PAPERLESS_SECRET_KEY` required or the service refuses to start | verified |
| OCR languages | same | `PAPERLESS_OCR_LANGUAGES` (extra tesseract packs), `PAPERLESS_OCR_LANGUAGE` default; image ships English/German/Italian/Spanish/French; Chinese pack must be checked in the pinned image | verified (mechanism) / **verify chi_sim in image** |
| Concurrency | same | `PAPERLESS_TASK_WORKERS` (default 1) × `PAPERLESS_THREADS_PER_WORKER`; no `PAPERLESS_OCR_THREADS` | verified |
| Tika/Gotenberg | same | `PAPERLESS_TIKA_ENABLED=false` default; endpoints configurable | verified |
| User mapping | same | `USERMAP_UID`/`USERMAP_GID` (default 1000); no `PAPERLESS_UID` | verified |
| URL/proxy | same | `PAPERLESS_URL`, `PAPERLESS_TRUSTED_PROXIES` | verified |
| Postgres | same | min 14; official compose pins `postgres:18` | verified |

---

## 7. Valkey

| Topic | Source | Conclusion | Status |
|---|---|---|---|
| Image | https://valkey.io/download/ | `valkey/valkey`; current 9.2.1 (2026-11-26); `-alpine` variants | verified |
| Auth | https://valkey.io/topics/security/ | ACL users recommended; legacy `requirepass` supported; `AUTH` required afterwards | verified |
| CLI options | https://github.com/valkey-io/valkey README | every `valkey.conf` directive is accepted as a `valkey-server` CLI option (`--requirepass`, `--appendonly`) | verified |
| Container env var | valkey.io | no documented container env var for the password; configuration is a mounted config file or CLI args | **unverified (absence)** |
| Persistence | https://valkey.io/topics/persistence/ | RDB default; `appendonly yes`; `appendfsync everysec`; RDB+AOF for stronger durability; cache may legitimately run without persistence | verified |
| Our approach | derived | runtime `0600` config inside the container generated from a Podman secret, then `exec valkey-server <config>` (no password in argv) | design |

---

## 8. Technitium

| Topic | Source | Conclusion | Status |
|---|---|---|---|
| Image | Technitium Docker docs / compose | `technitium/dns-server` | verified |
| Ports | same | 5380/tcp admin, 53/udp+tcp DNS; optional DoH/DoT ports not used | verified |
| Config path | same | `/etc/dns` (logs `/var/log/technitium/dns`) | verified |
| Admin password | Technitium DockerEnvironmentVariables | `DNS_SERVER_ADMIN_PASSWORD` or `DNS_SERVER_ADMIN_PASSWORD_FILE` | verified |
| First start only | same | environment variables are read only when the config file does not yet exist | verified |
| Split Horizon app | Technitium docs | mechanism exists; exact version/installation of the app to be checked for the pinned image | **verify at deploy** |

---

## 8.1 BentoPDF

| Topic | Source | Conclusion | Status |
|---|---|---|---|
| Image and build | https://www.bentopdf.com/docs/self-hosting/docker | self-hosted build `ghcr.io/alam00000/bentopdf-simple`; Docker Hub alternative documented as `bentopdfteam/bentopdf-simple`; user selected `bentopdf/bentopdf-simple` | verified (docs) / namespace to confirm |
| Container port | same | listens on **8080**; publish example `3000:8080` | verified |
| Persistence | same | stateless; optional `config.json` mount only | verified |
| Office conversion | same | requires HTTPS and `Cross-Origin-Opener-Policy: same-origin` + `Cross-Origin-Embedder-Policy: require-corp` | verified |
| Tag policy | user decision | `latest`, pinned by digest at deploy | decision |

---

## 9. Caddy

| Topic | Source | Conclusion | Status |
|---|---|---|---|
| Version | https://github.com/caddyserver/caddy/releases | 2.11.9 (2026-11-05) | verified |
| DNS module | https://github.com/caddy-dns/cloudflare | `github.com/caddy-dns/cloudflare`, module `dns.providers.cloudflare`; `tls { dns cloudflare {env.CF_DNS_API_TOKEN} }` | verified |
| Token permissions | same README | single-token mode needs `Zone.Zone:Read` + `Zone.DNS:Edit` for the zone (not DNS:Edit alone) | verified |
| Build | https://caddyserver.com/docs/build | `xcaddy build <version> --with github.com/caddy-dns/cloudflare@<version>` | verified |
| `caddy add-package` | https://caddyserver.com/docs/command-line | officially documented, flagged **experimental**; minimum version not published | verified/ **version floor unverified** |
| `trusted_proxies` / `client_ip_headers` | Caddy docs | global options (2.8+) for real client IP behind a trusted proxy | verify on pinned binary with `caddy validate` |
| TLS | Caddy docs | automatic HTTPS; DNS-01 avoids public records and port-80 dependency | verified |

**Risk:** the Arch package (2.11.7) lacks the module; the built binary must be
rebuilt on every Caddy security release and the build provenance recorded.

---

## 10. Cloudflare

| Topic | Source | Conclusion | Status |
|---|---|---|---|
| Email Sending status | https://developers.cloudflare.com/email-service/ | **Beta**; outbound transactional email; Free and paid; free plan sends only to verified destination addresses | verified |
| SMTP | https://developers.cloudflare.com/email-service/api/send-emails/smtp/ | host `smtp.mx.cloudflare.net`, port **465 implicit TLS**, username literal `api_token`, token permission **Email Sending: Edit**; 587/STARTTLS/25 not supported | verified |
| Sending DNS records | https://developers.cloudflare.com/email-service/configuration/domains/ | records live under `cf-bounce.<domain>`: MX route1/2/3, SPF TXT, DKIM TXT; DMARC only if none exists | verified |
| Subdomain onboarding | https://developers.cloudflare.com/email-service/configuration/subdomains/ | a subdomain is a separate sending domain and can be onboarded; `notify.${DOMAIN}` is allowed; zone cap 30 domains combined | verified |
| Free limits | https://developers.cloudflare.com/email-service/platform/pricing/ | free: verified destinations only; paid: 3,000/month included then $0.35/1,000 | verified |
| Tunnel install | https://developers.cloudflare.com/tunnel/get-started/ | `cloudflared service install <TOKEN>` official; service `cloudflared.service`; token in the unit | verified |
| Remote-managed config | same + dashboard docs | ingress stored by Cloudflare (dashboard/API), local config file not required | verified |
| Outbound-only | https://developers.cloudflare.com/tunnel/ | no inbound ports, no public IP, no port forwarding | verified |
| Access | https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/ | identity-aware proxy; deny-by-default; applies to proxied Cloudflare traffic | verified |
| Upload limits | https://developers.cloudflare.com/support/troubleshooting/http-status-codes/4xx-client-error/error-413/ | Free 100 MB, Pro 100 MB, Business 200 MB, Enterprise up to 5 GB (adjustable) | verified |
| Origin server name field | Cloudflare tunnel docs + user confirmation | `originRequest.originServerName` is supported for remote-managed routes | verified (user, 2026-12-06) |

---

## 11. Monitoring stack

| Topic | Source | Conclusion | Status |
|---|---|---|---|
| Prometheus config | https://prometheus.io/docs/prometheus/latest/configuration/configuration/ | `global`, `rule_files`, `scrape_configs`, `alerting.alertmanagers[].static_configs` | verified |
| Retention | https://prometheus.io/docs/prometheus/latest/command-line/prometheus/ | `--storage.tsdb.retention.time` and `--storage.tsdb.retention.size`; `--storage.tsdb.retention` deprecated | verified |
| Reload/validate | same + promtool docs | `--web.enable-lifecycle` + `POST /-/reload`; `promtool check config` / `check rules` | verified |
| Alertmanager route | https://prometheus.io/docs/alerting/latest/configuration/ | `receiver`, `group_by`, `group_wait`, `group_interval`, `repeat_interval`, `routes`, `matchers`; old `match` deprecated | verified |
| Alertmanager SMTP | same | SMTP settings are `global:` keys; receiver `email_configs` uses `smarthost`, `from`, `auth_username`, `auth_password_file`, `require_tls`, `tls_config` | verified |
| Alertmanager Telegram | same | `telegram_configs` supports `bot_token`/`bot_token_file`, `chat_id`/`chat_id_file`, `parse_mode` | verified |
| Inhibition | same | `source_matchers`/`target_matchers`/`equal` | verified |
| Validation | amtool docs | `amtool check-config` official | verified |
| node_exporter textfile | https://github.com/prometheus/node_exporter | `--collector.textfile.directory` enables it; timestamps unsupported; atomic write recommended | verified |
| node_exporter systemd | same | systemd collector is **disabled by default** and is enabled with `--collector.systemd`; `--no-collector.systemd` is a no-op | verified |
| blackbox_exporter | https://github.com/prometheus/blackbox_exporter | `/probe?target=&module=`; official relabel pattern; ICMP needs CAP_NET_RAW or ping group | verified |
| smartctl_exporter | https://github.com/prometheus-community/smartctl_exporter | `prometheuscommunity/smartctl-exporter`, `--smartctl.path`, port 9633, needs root or CAP_SYS_RAWIO; `smartctl_*` metrics | verified |
| systemd_exporter | https://github.com/prometheus-community/systemd_exporter | `prometheuscommunity/systemd-exporter`, port 9558, D-Bus access, `--systemd.collector.enable-restart-count` (not "restart-metrics") | verified |
| podman-exporter | https://github.com/containers/prometheus-podman-exporter | repo moved to `containers/`; image `quay.io/navidys/prometheus-podman-exporter`; port 9882; `CONTAINER_HOST` for container mode; plain HTTP/no auth by default; container control API **not documented** | verified / control API unverified |
| Grafana provisioning | https://grafana.com/docs/grafana/latest/administration/provisioning/ | datasources under `provisioning/datasources/*.yaml`, dashboard providers under `provisioning/dashboards/*.yaml` | verified |
| Grafana dashboard 1860 | https://grafana.com/grafana/dashboards/1860-node-exporter-full/ | "Node Exporter Full", requires job name `node`; content is revised over time → pin by JSON/revision | verified |

---

## 12. Backup, firewall, Ansible

| Topic | Source | Conclusion | Status |
|---|---|---|---|
| Restic flags | https://restic.readthedocs.io/en/stable/ | `init`, `backup`, `check`, `restore`, `forget`, `prune`; `--password-file` / `RESTIC_PASSWORD_FILE`; `check --read-data-subset` | verified |
| Mount guard | restic docs | **not** provided by Restic; the operator must verify the mountpoint/UUID before running | **by design** |
| firewalld | https://firewalld.org/documentation/man-pages/firewall-cmd.html | `--add-source`, zones, `--add-service/--add-port`, `--runtime-to-permanent`; sources bind traffic to a zone | verified |
| Ansible config | https://docs.ansible.com/ | `ansible.cfg` search order, YAML inventory, `--ask-vault-pass` / `--vault-password-file`, `become` | verified |

---

## 13. Items still unverified (must be closed before their phase)

| # | Item | Phase | How to close |
|---|---|---|---|
| U1 | BentoPDF Docker Hub namespace (`bentopdf/bentopdf-simple` vs documented `bentopdfteam/bentopdf-simple`) | 4 | verify the repository returns the expected image before pull; port 8080 and statelessness confirmed from official docs (2026-12-06) |
| U2 | `PAPERLESS_REDIS_FILE` exact support in the pinned version | 4 | image docs / test start |
| U3 | `chi_sim` OCR pack present in the pinned Paperless image | 4 | `docker run ... tesseract --list-langs` in the app image |
| U4 | Technitium Split Horizon app availability | 5 | official docs for the pinned image |
| U5 | Cloudflare Dashboard origin-server-name for Tunnel routes | 5 | resolved: supported (user, 2026-12-06) |
| U6 | `trusted_proxies`/`client_ip_headers` accepted by the pinned Caddy binary | 5 | `caddy validate` |
| U7 | Actual source address containers see from Caddy | 4 | diagnostic, set `PROXY_TRUSTED_CIDR` |
| U8 | Monitoring-subnet → host exporter reachability through firewalld | 6 | test in `NETWORK.md` §8; if source matching fails, stop |
| U9 | podman-exporter permission model and whether to enable it | 6 | decision + test; else alternative |
| U10 | Per-user Podman secret visibility | 2 | `podman secret ls` as each account |
| U11 | PostgreSQL 18 support in the deployed Vaultwarden version | 3 | user chose 18; confirm Vaultwarden starts/operates against it before Phase 4 |
| U12 | Cloudflare plan upload ceiling and Access/rate-limit features | 5 | Dashboard; record in acceptance |
| U13 | `SMTP_SECURITY=force_tls` behavior against Cloudflare 465 in the pinned Vaultwarden | 4 | real test email |
| U14 | Whether `HealthOnFailure=restart` is supported by the installed Podman | 2 | `podman run --help`; else use restart policy + health metric |
| U15 | Cockpit package/unit and TLS behavior on this Arch install | 4 | `pacman -Q cockpit`; verify |
| U16 | cold-disk filesystem, capacity and UUID | 7 | attach disk, read-only inspection |
| U17 | Exporter metric names used in rules (`podman_container_*`, `smartctl_device_smart_status`, `systemd_unit_state`) | 6 | compare each rule expression with the deployed `/metrics` output before enabling |

An unverified item is **not** a blocker for the whole project, but it is a
blocker for the phase that depends on it. It is never resolved by assumption.
