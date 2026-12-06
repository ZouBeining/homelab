# Backup and Restore

> **Status:** scope, medium, encryption and the fail-closed mount guard are
> **Confirmed** by the baseline. The repository path, disk UUID, mount point and
> password are placeholders. **No backup is "verified" until a restore drill has
> succeeded** — a green timer is not evidence.
>
> **Non-negotiable:** never back up a running PostgreSQL data directory by
> copying files. Use a logical dump (or `pg_basebackup` with a documented
> procedure). Never write a backup to `/`, `/home` or `/sda` when the cold disk
> is absent.

---

## 1. Medium and guard

| Property | Value |
|---|---|
| Medium | external 1 TB HDD, ext4, **no LUKS** |
| Repository | `${RESTIC_REPOSITORY}` on `${COLD_BACKUP_MOUNTPOINT}` |
| Encryption | Restic repository password (AES-256 / scrypt KDF per Restic design) |
| Goraisha custody | hand-copied by the user; on the server only `/etc/restic/repository-key` (`0600 root:root`) |
| Mount | only for backup/restore; not permanently mounted |
| Schedule | weekly, Sunday 03:00 local, `Persistent=true` |
| Verification | `restic check` after every run; monthly full restore drill |
| Retention | 14 daily, 8 weekly, 12 monthly, 1 yearly; prune monthly |

### 1.1 Fail-closed mount guard

Before any Restic write, `scripts/lib/guards.sh` enforces:

1. `${COLD_BACKUP_MOUNTPOINT}` is a real mount point (`mountpoint -q`);
2. its source is a block device, not a directory on the root filesystem;
3. `findmnt --target` reports `FSTYPE=ext4` (or the user-approved filesystem);
4. the UUID equals `${COLD_BACKUP_UUID}`;
5. the mount is writable and free space ≥ the estimated backup size + 10 %;
6. `/sda` is still the expected ext4 UUID (so the source is what we think it is);
7. the repository path exists or is explicitly being initialized.

Any failure ⇒ `exit 1` with a clear message. **No fallback path is allowed.**
The guard is tested by physically disconnecting the disk (Phase 7).

Directory guard for staging:

```bash
case "$(readlink -f "$STAGING")" in
  /sda/backups/staging) : ;;
  *) echo "refusing unexpected staging path: $STAGING" >&2; exit 1 ;;
esac
```

---

## 2. Backup scope

| Content | Backup? | Method | Notes |
|---|---|---|---|
| `/etc` (selected) | yes | file-level | exclude caches, pacman sync DB; include `fstab`, NetworkManager, firewalld, sshd, sysctl, journald, logind, snapper configs |
| `/etc/caddy` + Caddy state | yes | file-level | includes tokens → repository is encrypted; consider rotating after a repo exposure |
| `/etc/cloudflared` | yes | file-level | tunnel token |
| `/etc/restic` | **no** | — | password must not be inside its own backup dependency; custody is handwritten |
| Podman Quadlet files | yes | file-level + Git | live copies under `/etc/containers/systemd`, `/home/<owners>/.config/containers/systemd`; source in `configs/quadlet` |
| Podman secret **manifest** | yes | generated text | names/consumers/regeneration procedure — **no values** |
| All appdata | yes | file-level | `/sda/appdata` |
| User data | yes | file-level | `/sda/data` |
| PostgreSQL (shared + Vaultwarden) | yes | `pg_dump -Fc` per DB + `pg_dumpall --globals-only` | consistent logical dump in staging |
| Valkey data | **no** | — | caches are regenerable; if a future use becomes authoritative, add a dump |
| Prometheus TSDB | **no** | — | large and regenerable; config/rules are backed up |
| Prometheus/Alertmanager/Grafana config | yes | file-level | Grafana's SQLite is included for convenience; dashboards are also in Git |
| Grafana SQLite DB | yes | file-level | `/sda/appdata/grafana/data` |
| Ansible project | yes | Git + file-level copy | `configs/ansible` |
| Service inventory / recovery docs | yes | this repository | include a copy in the repository |
| Container images | **no** | — | re-pull pinned digests |
| Caches, logs, `pacman` cache | **no** | — | excluded; document why |
| `/home` | selective | file-level | user's dotfiles only if the user wants; not required for service restore |
| Cold-disk filesystem metadata | n/a | — | ext4; no LUKS |

Excluded paths are listed in `configs/restic/excludes.txt` with a comment each.

### 2.1 Secret recovery material

Podman secret values are not extractable from a backup in a portable way, and
storing plaintext values in the repository is a deliberate risk. The design
therefore backs up a **manifest** and a **regeneration runbook**, not the values:

| Secret | Recovery method after a disaster |
|---|---|
| PostgreSQL role goraishes | reset after restoring the logical dump (`ALTER ROLE ...`), then update the consumer secret |
| Nextcloud DB password | reset role; update `config.php`/secret and restart |
| Vaultwarden DB password | reset role; recreate `DATABASE_URL` secret; restart |
| `paperless-ngx-secret-key` | regenerate (invalidates sessions/signatures, not documents) and record |
| SMTP/DNS/Tunnel tokens | re-mint in Cloudflare with the documented permissions |
| Telegram bot | re-issue via BotFather (or use the hand-copied token) |
| Grafana admin | user-known account; reset via CLI if needed |
| Restic password | **hand-copied only**; cannot be regenerated |
| Vaultwarden users' vault data | password derived from the user's master password; no admin token exists; the user must be able to unlock the vault |

The manifest lives at `/sda/appdata/homelab-secrets-manifest.txt`, is generated
from `configs/secrets-manifest.example`, and contains **no values**.

---

## 3. Schedule and units

| Unit | Schedule | Purpose |
|---|---|---|
| `restic-backup.service` | oneshot, triggered by timer | dump DBs, run Restic, check |
| `restic-backup.timer` | weekly Sun 03:00, `Persistent=true`, `RandomizedDelaySec=15m` | weekly backup |
| `restic-prune.service`/`.timer` | monthly, day 1 04:30 | `forget` + `prune` + `check` |
| `restic-drill.timer` | monthly reminder (does not auto-restore) | prompts the operator to run the drill |

All units run as root with hardening:

```ini
ProtectSystem=strict
ProtectHome=read-only
PrivateTmp=yes
NoNewPrivileges=yes
ReadWritePaths=${COLD_BACKUP_MOUNTPOINT} /sda/backups/staging /sda/backups/restic-cache
Environment=RESTIC_CACHE_DIR=/sda/backups/restic-cache
```

`RequiresMountsFor=${COLD_BACKUP_MOUNTPOINT}` is **not** used: the disk is
deliberately absent most of the time, and systemd must not auto-mount an
unexpected device. The guard decides.

---

## 4. Database dumps

The shared instance:

```bash
sudo -u podman podman exec postgres pg_dumpall --globals-only > staging/globals.sql
for db in nextcloud paperless; do
  sudo -u podman podman exec postgres pg_dump -Fc --no-owner --dbname="$db" > "staging/${db}.dump"
done
```

Vaultwarden instance:

```bash
sudo -u vaultwarden podman exec vaultwarden-postgres pg_dumpall --globals-only > staging/vaultwarden-globals.sql
sudo -u vaultwarden podman exec vaultwarden-postgres pg_dump -Fc --no-owner --dbname=vaultwarden > staging/vaultwarden.dump
```

Rules:

- `pg_dump` produces a consistent snapshot without stopping the database.
- `--no-owner` avoids role-mapping failures on restore (roles are restored from
  globals or recreated).
- The dump files are written with `umask 077`, inside `/sda/backups/staging`
  only, and are removed after a successful `restic backup`.
- A failed dump aborts the backup (do not back up a stale or empty dump).
- Do not add `--clean` to `pg_dump` for an archive-format dump.
- Verify the dump is non-empty and restorable in a scratch database during the
  monthly drill.

---

## 5. Restic commands

Initialization (one time, explicit approval):

```bash
sudo install -d -m 0700 "${COLD_BACKUP_MOUNTPOINT}/restic"
sudo restic -r "${RESTIC_REPOSITORY}" --password-file /etc/restic/repository-key init
```

Backup:

```bash
sudo restic -r "${RESTIC_REPOSITORY}" --password-file /etc/restic/repository-key \
  backup /etc /sda/appdata /sda/data /sda/backups/staging \
  --exclude-file /etc/restic/excludes.txt \
  --tag homelab --tag "week $(date +%G-%V)" \
  --one-file-system
```

- `--one-file-system` prevents crossing into mounts that happen to be attached.
- `--exclude-file` is version-controlled and reviewed; it never excludes a
  directory whose loss would be unrecoverable.
- `--one-file-system` is intentionally **not** used: a future media disk mounted
  under `/sda/data/jellyfin` must still be backed up. Only explicit paths are
  passed to Restic, so `/proc`, `/sys` and other mounts are never walked.
- The cold disk is **not** backed up into itself.
- The repository cache stays on `/sda` (`RESTIC_CACHE_DIR`), not on the cold
  disk.

Check:

```bash
sudo restic -r "$RESTIC_REPOSITORY" --password-file /etc/restic/repository-key \
  check --read-data-subset=1/7
```

- Structural check after every backup.
- `--read-data-subset` rotates weekly; a full `--read-data` runs quarterly.
- After `forget --prune`, run `check` again.

Forget/prune:

```bash
sudo restic -r "$RESTIC_REPOSITORY" --password-file /etc/restic/repository-key \
  forget --keep-daily 14 --keep-weekly 8 --keep-monthly 12 --keep-yearly 1 --prune
```

---

## 6. Backup script behavior and metrics

`scripts/backup.sh`:

1. `set -Eeuo pipefail`, `umask 077`, trap to remove staging.
2. Guard (§1.1); abort if any check fails.
3. Check free space ≥ `BACKUP_MIN_FREE_GB` and repository lock state.
4. Dump databases (§4); abort on any non-zero exit or empty file.
5. Run Restic backup with tags; capture the snapshot ID.
6. Run `restic check` (subset) and record the result.
7. Write metrics atomically to the textfile collector directory:
   `homelab_backup_last_success_timestamp_seconds`,
   `homelab_backup_duration_seconds`, `homelab_backup_exit_code`,
   `homelab_backup_snapshot_size_bytes` (from `stats`), and
   `homelab_backup_last_snapshot_id` as an info metric only if labels are safe.
8. Remove staging dumps **only** after a successful backup + check.
9. On failure: leave staging for diagnosis, write `exit_code=1`, exit non-zero.

The timer's failure is surfaced by the backup alert; it must never be silently
"retried until green".

---

## 7. Restore principles

- Restore into a **safe path first** (`/sda/restore-drill/<date>/...` or a
  scratch container/database), verify, then swap.
- Never restore over live appdata while the service is running.
- Snapshot the live state before a production restore (`snapper -c root create
  -d "before restore"` for host files; a fresh Restic run for data).
- Restore with `--verify`? Restic verifies checksums on read; for a targeted
  restore use `restic restore <snapshot> --target <dir> --include <path>`.
- After restore, fix ownership and modes, then start the service and run its
  acceptance checks.
- Secrets: recreate/rotate per §2.1; never assume the old Podman secret still
  exists (a rebuilt host has none).

---

## 8. Restore runbooks

### 8.1 One container corrupted (config/image)

```bash
sudo -u podman systemctl --user stop <service>
# keep the data; remove and recreate only the container from Quadlet
sudo -u podman systemctl --user start <service>
# verify; if config is wrong, restore just that path:
sudo restic -r "$RESTIC_REPOSITORY" --password-file /etc/restic/repository-key \
  restore latest --target /sda/restore-drill/$(date +%F) --include /sda/appdata/<service>
```

### 8.2 One service's data corrupted

1. Stop the service.
2. Snapshot/copy the current (corrupt) directory aside for forensics.
3. Restore the last good snapshot of that path to a safe directory.
4. Compare/merge deliberately; then swap with correct ownership.
5. Start, verify core function, then delete the forensic copy when satisfied.

### 8.3 PostgreSQL instance restore (shared)

```bash
# 1. stop consumers (nextcloud, paperless)
# 2. restore role globals only if roles are missing
psql -U postgres -f staging/globals.sql
# 3. recreate the database and restore the archive
createdb -U postgres -O nextcloud nextcloud_restore
pg_restore -U postgres --no-owner -d nextcloud_restore staging/nextcloud.dump
# 4. verify row counts / app-level checks
# 5. switch: rename databases or restore in place after a final dump
```

In-place restore example (after a verified scratch restore):

```bash
sudo -u podman podman exec -i postgres psql -U postgres -c 'DROP DATABASE nextcloud;'
sudo -u podman podman exec -i postgres createdb -U postgres -O nextcloud nextcloud
sudo -u podman podman exec -i postgres pg_restore -U postgres --no-owner -d nextcloud < staging/nextcloud.dump
```

`DROP DATABASE` is destructive and requires approval. The scratch restore is
the evidence that justifies it.

### 8.4 Vaultwarden full restore

1. Restore `/sda/appdata/vaultwarden` and the isolated PostgreSQL dump.
2. Recreate `/etc` secrets/units as needed; `vaultwarden-postgres` must be
   started first.
3. Recreate the `vaultwarden-postgres` secret (new password) and update the 
   `DATABASE_URL` secret, or restore the original role password from the dump
   if the user chooses.
4. Start Vaultwarden; verify login with the user's master password, item
   decryption, attachments and `/admin` still disabled.
5. No `ADMIN_TOKEN` is added to "fix" access.

### 8.5 Nextcloud full restore

1. Restore `/sda/appdata/nextcloud` (including `config.php`) and
   `/sda/data/nextcloud`.
2. Restore the database dump.
3. Ensure the DB password in `config.php` matches the restored role (reset both
   if needed).
4. Start postgres, cache, then Nextcloud; run `occ status`, `occ files:scan
   --all` if needed.
5. Verify login, files, app store disabled/enabled state, and SMTP.
6. Never point Nextcloud at the old cache without authentication.

### 8.6 Paperless full restore

1. Restore appdata + media/consume/export + DB dump.
2. Restore/recreate `PAPERLESS_SECRET_KEY` (regeneration only invalidates
   sessions).
3. Start postgres, paperless-cache, then the app; run the document count and a
   search + OCR test.
4. Verify Chinese/English OCR still works.
5. Tika/Gotenberg remain disabled.

### 8.7 System configuration restore (host alive)

Restore selected `/etc` files from Restic to a staging path, diff against live,
then copy the intended files. Re-enable units with `systemctl daemon-reload`.
Systemd/journald/sshd changes need the second SSH session open.

### 8.8 System disk failure

1. Reinstall Arch Linux following `INSTALL.md` (the only place destructive
   partitioning is documented; it is for a **new** disk, never the surviving
   `/dev/sda`).
2. Verify `/sda` is intact by UUID; do **not** format it.
3. Restore `/etc`, Quadlet, Caddy, Prometheus/Alertmanager/Grafana config,
   `/sda/appdata`, `/sda/data`, and database dumps from Restic.
4. Recreate Podman secrets and accounts (UID/GID from `variables.md`); verify
   ownership matches the restored files.
5. Rebuild Caddy, re-issue certificates, restart in dependency order.
6. Run the acceptance suite.

### 8.9 `/dev/sda` data-disk failure

- The system disk survives; the data disk is replaced with a new one.
- Recreate the filesystem **only on the new device** after verifying it is new
  (size/serial), mount it at `/sda`, and restore from the cold backup.
- All application data and user data are lost since the last backup; state the
  gap honestly in the incident record.
- Database dumps restore the applications; media restore from the file backup.

### 8.10 Cold backup disk failure

- Previous backups are lost with the disk (unless a second copy exists).
- Replace the disk, verify it is new, `restic init` a new repository, and accept
  the gap; keep the password safe.
- No backup is better than a false "backup OK": the alert must fire for a
  missing disk.

### 8.11 Lost Restic password

**The repository cannot be decrypted.** Restic has no recovery backdoor. The
only mitigations are the hand-copied copies kept off-server. If all copies are
lost:

- the encrypted data is unrecoverable;
- rebuild from the live system and start a new repository;
- record the incident and the data loss.

This is stated plainly in `security.md` and in the acceptance checklist.

---

## 9. Monthly restore drill (mandatory)

Run on the first weekend of each month; record evidence in
`acceptance.md`/the drill log.

- [ ] Cold disk UUID/mount/filesystem verified.
- [ ] `restic snapshots` shows the expected latest snapshot and tags.
- [ ] `restic check --read-data-subset=1/7` passes.
- [ ] Restore a random appdata directory to `/sda/restore-drill/<date>`; compare
      file count and a checksum sample; then delete the drill copy.
- [ ] Restore one database dump into a **scratch** database/container and run a
      query; drop the scratch DB.
- [ ] Restore Vaultwarden attachments or Nextcloud files and open one item.
- [ ] Confirm no drill wrote to production paths.
- [ ] Confirm the password is still in the off-server custody location.
- [ ] Record date, operator, snapshot ID, result, duration.
- [ ] Delete old drill data and check `/sda` free space.

A failed drill is a **critical** finding: stop trusting the backup until fixed.

---

## 10. Acceptance checklist

- [ ] Repository initialized and encrypted.
- [ ] Goraisha opens the repo and exists off-server.
- [ ] Guard fails closed when the disk is unmounted/wrong UUID (tested).
- [ ] No backup path can fall back to `/`, `/home` or `/sda`.
- [ ] Database dumps are consistent and restore-tested.
- [ ] Every persistent service is covered or explicitly excluded with a reason.
- [ ] `restic check` passes after the last backup.
- [ ] Weekly timer enabled with `Persistent=true`.
- [ ] Backup metrics are exported and the missed-backup alert fires.
- [ ] Monthly drill completed at least once with evidence.
- [ ] Restore runbooks for Vaultwarden, Nextcloud, Paperless and PostgreSQL were
      read/executed at least once.
- [ ] The lost-password risk is accepted in writing.
