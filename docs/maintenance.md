# Maintenance, Upgrades and Rollback

> **Every change follows 检查 → 计划 → 批准 → 实施 → 验证 → 记录.**
> A snapshot or backup is taken **before** the change, not after. "Upgrade" and
> "rollback" are not guesses: each has a named artifact and a verification step.

---

## 1. Change classes

| Class | Examples | Required before | Rollback |
|---|---|---|---|
| A — read-only | inspect, query | nothing | n/a |
| B — reversible config | Quadlet edit, Caddy site, alert rule | render/validate, diff review | previous file + reload |
| C — package/kernel upgrade | `pacman -Syu`, kernel, drivers | Snapper pre-snapshot, backup | boot snapshot + rollback |
| D — image upgrade | pinned container tag change | app backup + DB dump | previous tag (and restore if migration ran) |
| E — database major upgrade | PostgreSQL 18 → next | full backup + tested restore + maintenance window | restore old cluster or revert filesystem |
| F — destructive | restore over production, delete data, fsck repair | separate explicit approval, itemized plan | tested backup / snapshot |

Never combine D and E in one change. Never combine a system upgrade and an
application upgrade in one window.

---

## 2. Snapshot model (Btrfs system disk)

Already installed/per the baseline: Snapper (`root`, `home`), automatic timeline,
`snap-pac`, GRUB snapshot entries via grub-btrfs.

| Concept | Meaning | Not equivalent to |
|---|---|---|
| Snapper snapshot | local, point-in-time Btrfs state of a subvolume | a backup copy on another disk |
| `snap-pac` pre/post | automatic snapshot around Pacman transactions | automatic rollback |
| grub-btrfs boot entry | boot the system **read-only-ish** from a snapshot for inspection | restoring the system |
| `snapper rollback` | make a chosen snapshot the new default subvolume | restoring `/sda` or user data |
| Restic | off-disk encrypted backup | instant rollback of the OS |

**A GRUB snapshot entry is not an automatic rollback.** It lets you *boot* an
older state; you still must decide and execute the rollback.

### 2.1 Before a system change

```bash
sudo snapper -c root create -d "pre-change: <description>"
sudo snapper -c home create -d "pre-change: <description>"
snapper -c root list | tail
```

`/sda` (ext4) has no snapshots. Data changes require a Restic run; do not assume
the system snapshot protects application data.

### 2.2 Rollback a system change

1. Boot the desired snapshot from GRUB (test boot).
2. Verify the problem is gone **in the booted snapshot**.
3. Run `sudo snapper -c root rollback <N>` (or the documented subvolume swap),
   then reboot.
4. `snapper -c root list` and confirm the new default.
5. Regenerate GRUB if needed (`grub-mkconfig -o /boot/grub/grub.cfg`).
6. Re-apply any intentional post-snapshot changes that must be kept.

Do not roll back `/home` or `/sda` to "fix" an application problem without
reading the application runbook: user data written after the snapshot would be
lost.

---

## 3. System upgrade procedure

```bash
# 0. Inspect
uname -r; pacman -Q linux-lts; checkupdates 2>/dev/null || pacman -Sy --print-format '%n %v'
# 1. Plan: read Arch news (https://archlinux.org/news/) for manual interventions.
# 2. Snapshot (snap-pac will also snapshot around the transaction)
sudo snapper -c root create -d "pre-upgrade $(date +%F)"
# 3. Backup critical config/appdata before a large upgrade
sudo /usr/local/sbin/homelab-backup        # Phase 7 script, cold disk attached
# 4. Upgrade
sudo pacman -Syu
# 5. Verify
sudo mkinitcpio -P            # if kernel/initramfs packages changed
sudo grub-mkconfig -o /boot/grub/grub.cfg
sudo systemctl daemon-reload
# 6. Reboot into linux-lts, then run:
uname -r; systemctl --failed; journalctl -b -p err --no-pager | tail -50
```

- Keep `linux-lts` as the default boot entry; a normal `linux` kernel is a
  manual choice in GRUB.
- Do not remove the currently running kernel's fallback until the new one has
  booted.
- zram, swap and hibernation settings are not to be overwritten; verify with
  `zramctl`, `swapon --show`, `systemctl status systemd-zram-setup@zram0`.

---

## 4. Container image upgrades

Policy: pinned stable services never auto-update. `latest` is permitted only for
services allowed by the baseline and still requires this procedure.

1. **Inspect:** current image + digest, upstream release notes/changelog, breaking
   changes, migration steps, minimum versions (DB, PHP, plugins).
2. **Backup:** application data + DB dump (Phase 7 run) and record the snapshot.
3. **Plan:** new tag/digest; update `configs/env.example` and the Quadlet
   template; note the exact rollback tag.
4. **Approve:** phase-level approval for the service.
5. **Implement:** `podman pull` the pinned image, update the rendered unit,
   `daemon-reload`, restart.
6. **Verify:** health, login, core function, logs, data persistence, no
   migration error, resource use.
7. **Record:** old/new digests and the test evidence.

Rollback:

```bash
# Re-pin the previous digest, daemon-reload, restart.
# Restore appdata only if the new version migrated data irreversibly.
```

Prefer `Image=<repo>@sha256:<digest>` for critical services so a moved tag cannot
silently change the image.

Database migrations are the main irreversible risk: always take a logical dump
immediately before the first start of a new major application version.

---

## 5. Caddy rebuild and upgrade

Caddy is built with `xcaddy` and the Cloudflare DNS module.

1. Read the Caddy release notes and the plugin compatibility notes.
2. Record the intended versions (`CADDY_VERSION`, `XCADDY_VERSION`,
   `CLOUDFLARE_DNS_MODULE_VERSION`).
3. Validate the existing Caddyfile against the new binary on a copy.
4. Build to a temporary path, `caddy version`, `caddy list-modules`, then swap.
5. Reload; verify TLS issuance/renewal for one hostname and a public probe.
6. Keep the previous binary for rollback.
7. If the distro `caddy` package is upgraded, it does **not** update
   `/usr/local/bin/caddy`; rebuild deliberately.

Never run `caddy add-package` (experimental) as an unattended upgrade.

---

## 6. PostgreSQL major-version upgrade (separate task)

A major upgrade is **not** a normal image update. It requires a maintenance
window, a tested restore and an explicit plan.

### Option A — dump/restore (preferred for this single node)

1. Stop all consumers (Nextcloud, Paperless, Vaultwarden).
2. Take a final logical dump of every database + globals.
3. Initialize a **new** cluster with the new major (new PGDATA directory; never
   reuse the old directory).
4. Restore globals/databases; use `--no-owner`; re-grant/alter as needed.
5. Start with the new image tag, verify `pg_up`, app logins and row counts.
6. Keep the old cluster directory untouched until acceptance; then archive it
   for the rollback window.

### Option B — `pg_upgrade`

Use only with the official `pg_upgrade` procedure for the chosen versions,
including the `--check` run and the correct `old`/`new` binaries. It still
requires a full backup and a tested rollback.

Rollback: revert the image tag and PGDATA to the old cluster; never let a new
major write to the old cluster. If the new version already ran, the rollback is
restore-from-backup, not a downgrade in place.

---

## 7. Optional components

### 7.1 Tika and Gotenberg (disabled by default)

Enable only if the user needs Office/email attachment extraction:

1. Review the official Paperless-ngx documentation for the required versions.
2. Start the retained units (`tika`, `gotenberg`) with resource limits.
3. Set `PAPERLESS_TIKA_ENABLED=true` and the endpoints; restart Paperless.
4. Verify a document type that needs Tika/Gotenberg.
5. Disable by reversing the env and stopping the units; they must not run
   otherwise.

The units are not pulled into the application unit's dependencies while
disabled.

### 7.2 ntfy (disabled by default)

See `monitoring.md` §9 for the enable/disable runbook.

### 7.3 Jellyfin transcoding (future chapter — documentation only)

Current state: direct play only; no GPU passthrough, no hardware transcoding.
Enabling transcoding would require a separate approved design covering the
NVIDIA 940MX driver/runtime, container device access, `nvidia-container-toolkit`,
Jellyfin hardware acceleration settings, power/thermal impact and a rollback.
**Nothing in this repository enables it.**

### 7.4 Linux desktop notifications

Optional, out of initial scope. A desktop client subscribing to Alertmanager is
not part of the server's critical path.

---

## 8. Routine tasks

| Frequency | Task | Command/notes |
|---|---|---|
| daily | check failed units | `systemctl --failed`, `systemctl --user --failed` |
| daily | check alerts | Alertmanager UI/API, email/Telegram |
| weekly | disk usage | `df -hT`, `btrfs filesystem usage /`, `du -xsh /sda/*` |
| weekly | backup + check | `systemctl start restic-backup.service`; `restic check` |
| weekly | review new Arch news and security advisories | do not auto-upgrade |
| monthly | restore drill | `backup-restore.md` §9 |
| monthly | SMART + scrub | `smartctl -a`, `btrfs scrub start -B /` |
| monthly | prune images | `podman image prune` (never `--all` blindly; pinned images are retained) |
| monthly | log growth | `journalctl --disk-usage`, vacuum only per policy |
| quarterly | secret/credential review | rotate SMTP tokens, review Access policy |
| quarterly | firewall/exposure review | `ss -lntup`, `firewall-cmd --list-all-zones` |
| yearly | PostgreSQL major evaluation | not an automatic upgrade |

### 8.1 Safe cleanup

```bash
sudo -u podman podman image prune          # dangling only
sudo -u podman podman system df
sudo journalctl --vacuum-time=30d          # respect journald config
sudo restic -r "$RESTIC_REPOSITORY" --password-file /etc/restic/repository-key \
  forget --keep-daily 14 --keep-weekly 8 --keep-monthly 12 --keep-yearly 1 --prune
```

Never run `podman system prune --all --volumes` on this host: it can remove
images needed for rollback and volumes; the design uses bind mounts, but the
command is still forbidden without an approved plan.

---

## 9. Service inventory for upgrade planning

| Service | Upgrade risk | Pre-check | Rollback |
|---|---|---|---|
| PostgreSQL | **high** (data format) | major-version support matrix, dump | restore old cluster |
| Vaultwarden | medium (DB schema) | release notes, backup | previous tag + DB restore |
| Nextcloud | **high** (DB/app migrations) | release notes, app compatibility, backup | previous tag + DB/files restore |
| Paperless-ngx | high (migrations, index) | release notes, backup | previous tag + restore |
| Jellyfin | medium | release notes | previous tag |
| BentoPDF | unknown until identified (C3) | project changelog | previous tag |
| Technitium | medium | zone export/backup | previous tag + config restore |
| Caddy | medium | build + validate | previous binary/Caddyfile |
| Prometheus | low | config validation | previous binary/config |
| Grafana | low-medium | dashboard/datasource compat | previous tag |
| Alertmanager | low | `amtool check-config` | previous tag/config |
| Valkey | low for caches | persistence decision | recreate (cache loss acceptable) |
| Restic | low | repo compatibility (restic repo format is versioned) | previous binary; do not mix versions on writes without reading release notes |

---

## 10. Maintenance record template

```text
Date / operator:
Change class: B/C/D/E/F
What was observed:
What was planned (files, commands, versions):
Approval reference:
Pre-change snapshot / backup ID:
What was executed:
Verification evidence (commands + output summary):
Rollback performed? (yes/no, why):
Open items:
```

Append to the operator's log and, for acceptance-relevant changes, to
`acceptance.md`.
