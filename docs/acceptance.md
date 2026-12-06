# Acceptance Gates and Evidence

> **This file is not a checklist to tick optimistically.** A gate is met only when
> the stated command/test was executed and its output recorded. "Basically
> works", "should be fine" and "the config looks right" are **failed** results.
>
> **Current status: NOT ACCEPTED.** No deployment has been executed from this
> repository; every result below is `not run` until an operator records evidence.
> Do not copy this file to a release note claiming completion.

---

## 0. How to record

For every item, fill:

| Field | Content |
|---|---|
| Result | `pass` / `fail` / `not run` / `blocked` |
| Evidence | command + key output, screenshot path, or log excerpt (no secrets) |
| Date | ISO date |
| By | operator |
| Notes | deviations, follow-up |

An item is `blocked` only when a named decision/variable is open; it is never
`pass` because it was skipped. A single `fail` on a "hard gate" blocks Phase 9.

---

## 1. Phase gates

### G0 — Read-only inspection

| # | Check | Result | Evidence |
|---|---|---|---|
| G0.1 | OS is the existing Arch Linux; LTS kernel running | not run | |
| G0.2 | Disk layout matches baseline (`sdb` Btrfs, `sda` ext4 at `/sda`) | not run | |
| G0.3 | UUIDs recorded; `/sda` mount verified | not run | |
| G0.4 | Btrfs subvolumes listed and consistent | not run | |
| G0.5 | Users/UID/GID/subuid recorded; no collision | not run | |
| G0.6 | RAM/zram/swap baseline recorded | not run | |
| G0.7 | Network/DNS/firewalld/Snapper/GRUB state recorded | not run | |
| G0.8 | No modification made in Phase 0 | not run | |

### G1 — Accounts and directories

| # | Check | Result | Evidence |
|---|---|---|---|
| G1.1 | `podman`, `vaultwarden`, `network` accounts exist with documented IDs | not run | |
| G1.2 | subuid/subgid present, non-overlapping, mapping works | not run | |
| G1.3 | appdata/data directories exist with intended owner/mode | not run | |
| G1.4 | No `0777`, no wrong owner, no overwritten data | not run | |
| G1.5 | `/sda` guard passes before every write | not run | |
| G1.6 | Linger enabled for both rootless accounts | not run | |

### G2 — Podman/Quadlet foundation

| # | Check | Result | Evidence |
|---|---|---|---|
| G2.1 | Rootless graphroot on `/sda` for both accounts | not run | |
| G2.2 | Rootful graphroot change approved/migrated or deferred | not run | |
| G2.3 | Networks exist; no published ports | not run | |
| G2.4 | Secret stores per user contain the intended names only | not run | |
| G2.5 | Quadlet reload produces units without errors | not run | |
| G2.6 | `systemd-analyze verify` passes | not run | |
| G2.7 | No container running yet | not run | |

### G3 — Data services

| # | Check | Result | Evidence |
|---|---|---|---|
| G3.1 | `pg_isready` healthy; no host port | not run | |
| G3.2 | Separate app databases/roles; no app superuser | not run | |
| G3.3 | Vaultwarden PostgreSQL fully isolated | not run | |
| G3.4 | Both Valkey instances require auth; no shared instance | not run | |
| G3.5 | Restart preserves data; `RequiresMountsFor` effective | not run | |

### G4 — Applications (one gate per app)

| App | Login | Core function | Persistence | Ports | Limits | Health/logs | Not public | Result |
|---|---|---|---|---|---|---|---|---|
| Vaultwarden | not run | not run | not run | not run | not run | not run | not run | |
| Nextcloud | not run | not run | not run | not run | not run | not run | not run | |
| BentoPDF | not run | not run | not run | not run | not run | not run | n/a (public by design) | |
| Jellyfin | not run | not run | not run | not run | not run | not run | not run | |
| Paperless-ngx | not run | not run | not run | not run | not run | not run | not run | |
| Technitium | not run | not run | not run | not run | not run | not run | not run | |

### G5 — Edge/DNS

See §5 and §6 (hard gate). Result summary: not run.

### G6 — Monitoring

See §7. Result summary: not run.

### G7 — Backup

See §8. Result summary: not run.

### G8 — Automation/docs

| # | Check | Result | Evidence |
|---|---|---|---|
| G8.1 | `ansible-playbook --check` shows only expected changes | not run | |
| G8.2 | Second run is idempotent for stable resources | not run | |
| G8.3 | `secret-scan.sh` passes (tree + history) | not run | |
| G8.4 | Docs match live paths/ports/versions | not run | |
| G8.5 | Recovery runbooks reviewed | not run | |

---

## 2. System (hard gate)

| # | Requirement | Result | Evidence |
|---|---|---|---|
| S1 | System remains the original Arch Linux | not run | |
| S2 | LTS kernel boots and is the default | not run | |
| S3 | `/dev/sdb` not formatted or re-partitioned | not run | |
| S4 | `/dev/sda` not formatted or re-partitioned | not run | |
| S5 | `/sda` mounted correctly at the same path | not run | |
| S6 | Btrfs subvolume layout unchanged | not run | |
| S7 | Snapper functional (`root`, `home`) | not run | |
| S8 | zram and hibernation settings not overwritten | not run | |
| S9 | `admin` can sudo; second SSH session works | not run | |

Evidence commands: `findmnt`, `lsblk -f`, `blkid`, `btrfs subvolume list /`,
`snapper -c root list`, `zramctl`, `swapon --show`, `sudo -v`.

---

## 3. Containers (hard gate)

| # | Requirement | Result | Evidence |
|---|---|---|---|
| C1 | `podman` user works; rootless containers run | not run | |
| C2 | `vaultwarden` user is independent (store/network/secrets) | not run | |
| C3 | Technitium is the only rootful container | not run | |
| C4 | Every other service is rootless | not run | |
| C5 | Quadlet generates the expected units | not run | |
| C6 | Dependencies/ordering correct (`Wants`/`Requires`/`After`) | not run | |
| C7 | Container restart preserves data | not run | |
| C8 | Secrets absent from Git | not run | |
| C9 | Data directories follow least privilege | not run | |

Evidence: `podman ps`, `podman inspect`, `systemctl cat`, `restic`/restart tests,
`podman secret ls`, `stat`.

---

## 4. Network (hard gate)

| # | Requirement | Result | Evidence |
|---|---|---|---|
| N1 | `backend-network` not exposed | not run | |
| N2 | No database/cache host listener | not run | |
| N3 | Caddy listens on 80/443 | not run | |
| N4 | Containers publish only necessary loopback ports | not run | |
| N5 | firewalld rules effective, default drop | not run | |
| N6 | Tailscale access works | not run | |
| N7 | Cloudflare Tunnel works, outbound only | not run | |
| N8 | No public entry bypasses Caddy | not run | |
| N9 | Monitoring services are on `monitoring-network` | not run | |
| N10 | Exporter ports are allowed only from `${MONITORING_SUBNET}` | not run | |

Evidence: `ss -lntup`, `firewall-cmd --list-all-zones`, `curl` from LAN/tailnet/
mobile data, Dashboard screenshot (no secrets).

---

## 5. DNS (hard gate)

| # | Requirement | Result | Evidence |
|---|---|---|---|
| D1 | LAN DNS works for all official names | not run | |
| D2 | Tailscale DNS works | not run | |
| D3 | `.home.arpa` resolves | not run | |
| D4 | Official app domains resolve on LAN | not run | |
| D5 | Official app domains resolve on Tailscale | not run | |
| D6 | Host still uses external DNS | not run | |
| D7 | No forwarding loop | not run | |
| D8 | Split horizon tested on real clients | not run | |
| D9 | DNS service restart recovery tested | not run | |

Evidence: `dig` from LAN/tailnet, `resolvectl query`, Technitium logs, a client
re-query after restart.

---

## 6. Security and exposure (hard gate)

| # | Requirement | Result | Evidence |
|---|---|---|---|
| SEC1 | Vaultwarden not publicly published | not run | |
| SEC2 | Vaultwarden registration closed (tested) | not run | |
| SEC3 | Vaultwarden `/admin` unavailable | not run | |
| SEC4 | Vaultwarden has no `ADMIN_TOKEN` / `admin_token` | not run | |
| SEC5 | BentoPDF public path requires Access | not run | |
| SEC5a | Nextcloud public path works without Access (C1) and requires login | not run | |
| SEC6 | Cockpit not public | not run | |
| SEC7 | Grafana not public | not run | |
| SEC8 | Prometheus not public | not run | |
| SEC9 | Technitium not public | not run | |
| SEC10 | PostgreSQL not exposed | not run | |
| SEC11 | Podman API not exposed over TCP | not run | |
| SEC12 | Secrets not in Git | not run | |
| SEC13 | No unjustified rootful container | not run | |
| SEC14 | No `0777`, no over-broad mounts | not run | |
| SEC15 | SSH key-only; root login disabled; tested | not run | |
| SEC16 | No TLS skip-verify anywhere | not run | |
| SEC17 | Cloudflare tokens distinct and least-privilege | not run | |

Evidence: `curl` from outside, Vaultwarden config/`/admin`, `ss`, `git grep`,
`scripts/secret-scan.sh`, `sshd -T`, Caddyfile/unit review, Cloudflare token
page (no token values).

---

## 7. Email and notifications (hard gate)

| # | Requirement | Result | Evidence |
|---|---|---|---|
| E1 | Cloudflare Email Sending domain verified | not run | |
| E2 | SMTP 465 implicit TLS works | not run | |
| E3 | Vaultwarden test email received | not run | |
| E4 | Nextcloud test email received | not run | |
| E5 | Paperless test email received | not run | |
| E6 | Alertmanager email received | not run | |
| E7 | Telegram Bot works | not run | |
| E8 | Critical alert reaches both channels | not run | |
| E9 | Warning alert reaches both channels | not run | |
| E10 | Resolved notification arrives once | not run | |
| E11 | Info does not notify | not run | |
| E12 | ntfy disabled by default | not run | |
| E13 | Outlook legacy fallback retained and documented | not run | |

---

## 8. Monitoring (hard gate)

| # | Requirement | Result | Evidence |
|---|---|---|---|
| M1 | Prometheus scrapes all targets | not run | |
| M2 | Grafana works, provisioned datasource/dashboards | not run | |
| M3 | Alertmanager works | not run | |
| M4 | node-exporter works | not run | |
| M5 | blackbox-exporter works | not run | |
| M6 | podman-exporter works with restricted socket **or** documented alternative | not run | |
| M7 | smartctl exporter works | not run | |
| M8 | lm-sensors data works | not run | |
| M9 | systemd_exporter works | not run | |
| M10 | textfile collector works | not run | |
| M11 | node-exporter systemd collector is **not** enabled | not run | |
| M12 | Rules load; no `-alerts` filenames | not run | |
| M13 | Certificate-expiry alert evaluates | not run | |
| M14 | Backup metrics exist and are fresh | not run | |
| M15 | Real resource measurements replace the plan | not run | |

---

## 9. Backup (hard gate)

| # | Requirement | Result | Evidence |
|---|---|---|---|
| B1 | Restic repository initialized and encrypted | not run | |
| B2 | Cold-disk UUID verified | not run | |
| B3 | Unmounted disk ⇒ backup fails safely | not run | |
| B4 | Database backups consistent (logical) | not run | |
| B5 | All persistent services covered | not run | |
| B6 | Restic password stored independently | not run | |
| B7 | Restore drill succeeded | not run | |
| B8 | Restore documentation complete | not run | |
| B9 | Weekly timer and missed-backup alert | not run | |

---

## 10. Resources (hard gate)

| # | Requirement | Result | Evidence |
|---|---|---|---|
| R1 | Services stable under 8 GB RAM | not run | |
| R2 | No unneeded Tika/Gotenberg running | not run | |
| R3 | Jellyfin hardware transcoding disabled | not run | |
| R4 | Paperless OCR concurrency limited | not run | |
| R5 | PostgreSQL has sensible limits/parameters | not run | |
| R6 | Valkey has memory limits and policy | not run | |
| R7 | Prometheus retention time + size applied | not run | |
| R8 | Memory-pressure alert effective | not run | |
| R9 | No OOM kills in a representative load test | not run | |

Evidence: `systemctl show`, `podman inspect`, `free`, `memory.current`,
`/proc/pressure/*`, `journalctl -k | grep -i oom`, `promtool`/API queries.

---

## 11. End-to-end (Phase 9)

| # | Scenario | Expected | Result |
|---|---|---|---|
| E2E1 | Reboot the host | all units return; no failed units; apps reachable | not run |
| E2E2 | LAN client opens every app | HTTPS valid, login, core function | not run |
| E2E3 | Tailscale client opens every app | same | not run |
| E2E4 | Mobile data opens BentoPDF | Access required, works after login | not run |
| E2E4a | Mobile data opens Nextcloud | login page, authenticated upload works | not run |
| E2E5 | Mobile data probes every non-public hostname | blocked, no app response | not run |
| E2E6 | Stop one app container | alert fires; restart restores; no data loss | not run |
| E2E7 | Stop Caddy | public/LAN fail; containers stay up; restart recovers | not run |
| E2E8 | Stop cloudflared | public only fails; LAN/Tailscale unaffected | not run |
| E2E9 | Stop Technitium | clients fail to resolve internal names; host external DNS works; restart recovers | not run |
| E2E10 | Disconnect cold disk and run backup | guard fails closed, nothing written | not run |
| E2E11 | Full backup + restore drill | success with evidence | not run |
| E2E12 | Upgrade one noncritical service and roll back | verified | not run |
| E2E13 | Kernel/system upgrade (approved window) | boots, services return | not run |

---

## 12. Sign-off

```text
Project: HomeLab deployment
Acceptance date:
Operator:
Baseline documents: docs/PROMPT.md, docs/HANDOVER.md, docs/INSTALL.md (unchanged)

Hard gates:        pass __ / fail __ / not run __ / blocked __
Phase gates:       pass __ / fail __ / not run __ / blocked __
Decisions applied: C1 published (no Access); C2 single `network`; C3
`bentopdf/bentopdf-simple:8080`; C6 PostgreSQL 18; C8 `monitoring-network`; C12
HTTPS origin + origin server name.
Unverified items open:  U1..U17 (see docs/verification.md) __

Statement: every "pass" above has recorded evidence; every "fail" is listed
with an owner and a follow-up; nothing has been fabricated to close a gate.

Signature:
```

---

## 13. Not-accepted conditions

The deployment is **not** accepted if any of the following is true:

- a hard gate is `fail` or `not run`;
- Vaultwarden is reachable from the Internet, has open registration, or has an
  `ADMIN_TOKEN`;
- BentoPDF is reachable without Cloudflare Access;
- Nextcloud is **not** reachable through the Tunnel despite decision C1;
- a database, cache, Podman API, Cockpit, Prometheus, Grafana or Technitium is
  reachable from the Internet;
- the cold-disk guard can write to `/` or `/sda` when the disk is absent;
- a restore drill has never succeeded;
- a secret exists in Git/history or in a log;
- the image/tag/version is a guess (C3/C4 unresolved);
- the only "verification" is a configuration review.
