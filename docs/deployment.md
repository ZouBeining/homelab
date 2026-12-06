# Deployment Plan (Phase 0-9)

> **Execution contract.** This plan is written for an operator or an AI agent
> acting on the existing server. No step may be skipped, merged, or reordered
> without an explicit decision recorded in `docs/conflicts.md` and
> `docs/acceptance.md`.
>
> **Every step follows:** 检查 (inspect) → 计划 (plan) → 批准 (approve, if
> required) → 实施 (implement) → 验证 (verify) → 记录 (record).

---

## 0. Preconditions

| # | Precondition | Status if missing |
|---|---|---|
| P1 | The baseline documents (`PROMPT.md`, `HANDOVER.md`, `INSTALL.md`) are read and unchanged | stop |
| P2 | `docs/conflicts.md` decisions C1/C2/C3/C6/C8/C12 are answered | block the affected phase only |
| P3 | All **To be provided by user** variables in `variables.md` are supplied | block the phase that needs them |
| P4 | The user approves the exact operation list for the current phase | do not execute |
| P5 | A rollback point exists (Snapper snapshot for host changes; Restic for data changes) | do not execute |
| P6 | A second, independent SSH session (or physical console) is available for network/SSH/firewall changes | do not execute |
| P7 | The cold backup disk is physically present for Phase 7 | defer Phase 7 |

The user's stated **goal** is not an approval of individual destructive
operations. "Make Vaultwarden public" does not authorize a firewall change,
Tunnel route, or exposure change; each is approved separately.

---

## 1. Approval matrix

| Action class | Examples | Approval |
|---|---|---|
| Read-only inspection | `lsblk`, `findmnt`, `podman info`, `systemctl status`, `ss` | not required |
| Reversible config, no service impact | adding a Quadlet file, creating a network, writing appdata dirs | recorded plan + explicit go-ahead for the phase |
| Service start/stop | enabling a new unit, restarting Caddy | phase approval |
| Identity change | creating users, subuid changes, chown of new dirs | **explicit approval** |
| Host-wide storage config | changing rootful graphroot | **explicit approval** + migration plan |
| Firewall/reachability change | opening a port, new zone, Tunnel route | **explicit approval** + public-matrix check |
| Secret creation | any `podman secret create` | phase approval; values never printed |
| Destructive | partition/format/delete/overwrite/migrate data, `fsck` repair, `btrfs subvolume delete` | **separate explicit approval with itemized plan**, never inferred |
| Restore into production | restoring appdata/database over live paths | **explicit approval** + restore into a safe path first |

---

## Phase 0 — Read-only inspection

**Goal:** a factual inventory, no modification.

```bash
# Run as admin; all commands are read-only.
cat /etc/os-release; uname -a; uname -r
bootctl status 2>/dev/null || true
pacman -Q linux linux-lts podman caddy cloudflared firewalld snapper snap-pac grub-btrfs restic ansible
podman --version; podman info --format '{{.Store.GraphRoot}} {{.Store.GraphDriverName}}'
systemctl --version | head -1
findmnt -o TARGET,SOURCE,FSTYPE,OPTIONS
lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,UUID,MOUNTPOINTS
blkid
df -hT
sudo btrfs subvolume list /
sudo btrfs filesystem usage /
sudo tune2fs -l /dev/sda1
free -h; swapon --show; zramctl
ip -br addr; ip route
resolvectl status 2>/dev/null || cat /etc/resolv.conf
firewall-cmd --state; firewall-cmd --get-active-zones; firewall-cmd --list-all-zones
snapper -c root list; snapper -c home list
systemctl status grub-btrfsd --no-pager
getent passwd; getent group; cat /etc/subuid /etc/subgid
id admin
ss -lntup
```

Also record: hostname, timezone, locale, `/etc/fstab` (read-only), current
Podman networks (`podman network ls` rootful/rootless), current containers,
current images, and any existing `~/.config/containers/` files.

**Outputs:** `variables.md` filled with observed values; a list of every
deviation from the assumed baseline.

**Acceptance (Gate G0):**

- [ ] All key unknowns are recorded or explicitly marked "not present".
- [ ] Disk layout matches the baseline; no unexpected subvolume, mount or
      filesystem.
- [ ] No unhandled disk risk (failing SMART, full filesystem, wrong mount).
- [ ] Conflict list reviewed with the user.
- [ ] No command in this phase modified state.

**If anything is unexpected:** stop and report. Do not "fix" a disk layout in
Phase 0.

---

## Phase 1 — Service accounts and directories

**Goal:** identities and filesystem scaffolding, reproducibly.

### Steps

1. Choose and record UIDs/GIDs (system range) per `security.md` §2.2.
2. Create `podman`, `vaultwarden`, `network` (or `caddy` + `cloudflared` if C2
   chooses separate accounts). Check existing accounts first; never renumber.
3. Configure `/etc/subuid` and `/etc/subgid`; verify with `podman unshare`.
4. Create `/sda` directory scaffolding with `install -d -o ... -g ... -m ...`.
5. Configure `~<owner>/.config/containers/storage.conf` for the two rootless
   accounts.
6. Verify the mount guard (UUID, ext4) before every write.
7. Log every owner/mode in `acceptance.md`.

```bash
# Pattern; values come from variables.md, never guessed.
sudo install -d -m 0750 -o "${PODMAN_UID}" -g "${PODMAN_GID}" /sda/appdata/nextcloud
sudo install -d -m 0700 -o "${VAULTWARDEN_UID}" -g "${VAULTWARDEN_GID}" /sda/appdata/vaultwarden
```

### Gate G1

- [ ] `id` and `getent` show the intended accounts and no ID collision.
- [ ] subuid/subgid ranges are present, non-overlapping and map correctly.
- [ ] Every planned directory exists with the intended owner/mode.
- [ ] No existing data directory was overwritten or re-owned.
- [ ] `/sda` mount still correct; no filesystem change.
- [ ] No secret has been created yet (Phase 2 owns secrets).

**Rollback:** remove only the newly created empty directories and accounts that
have never been used. Do not remove a directory that contains data.

---

## Phase 2 — Podman and Quadlet foundation

**Goal:** runtime boundaries, networks, image storage, secrets, logging,
resource limits.

### Steps

1. **Rootless storage:** write `storage.conf`; verify `podman info`.
2. **Rootful storage (approval gate G2):** record current graphroot, list
   images/containers, apply `/etc/containers/storage.conf`, verify. If images
   exist and the user does not approve migration, keep the current rootful
   graphroot and re-plan.
3. **Quadlet directories:** `/etc/containers/systemd/` for Technitium;
   `~podman/.config/containers/systemd/`,
   `~vaultwarden/.config/containers/systemd/` for rootless services.
4. **User managers:** `sudo loginctl enable-linger podman vaultwarden`; verify
   with `loginctl show-user podman --property=Linger`.
5. **Networks:** create `.network` units for `backend-network`,
   `monitoring-network`, `vaultwarden-network` (and `ingress-network` only if a
   member is justified); `systemctl daemon-reload`; verify
   `podman network inspect`.
6. **Secrets:** create all Phase 3 secrets per `security.md` §4.2; verify only
   existence.
7. **Logging:** journald limits (see `configs/systemd/journald` notes); container
   `LogDriver=journald`.
8. **Base images:** pull the verified tags; record image IDs/digests in
   `verification.md` / `acceptance.md`.

### Gate G2

- [ ] `podman info` shows the approved graphroot for each account.
- [ ] Quadlet files are valid: `systemctl --user daemon-reload` (or root) emits
      no errors; `/usr/lib/systemd/system-generators/podman-system-generator`
      output exists; `systemctl --user list-unit-files '*.service'`.
- [ ] `systemd-analyze verify` passes for the generated units.
- [ ] Networks exist with the intended subnets and no published ports.
- [ ] Secrets exist in the correct per-user store; no value was printed.
- [ ] Linger is enabled; a reboot test starts user units without login.
- [ ] **No container is running yet** (Phase 3 starts the backends).

**Rollback:** remove Quadlet files, run `daemon-reload`, delete the newly
created networks and secrets, revert storage.conf. Deleting a secret after a
database was initialized destroys access to it — only do this before Phase 3.

---

## Phase 3 — Data services (PostgreSQL and Valkey)

**Goal:** healthy, isolated, secret-protected databases and caches.

### Steps

1. Confirm the chosen PostgreSQL major (**18**, decision C6) against the official
   support statements of Nextcloud, Paperless-ngx and Vaultwarden *at the
   deployment date*. Record the exact 18.x tag/digest with a date in
   `verification.md`.
2. Deploy the shared PostgreSQL (`postgres`) under `podman`; its data directory
   and secret `postgres-admin`; health check `pg_isready`.
3. Create per-application databases and roles (`nextcloud`, `paperless`) with
   separate secrets; no app receives the superuser.
4. Deploy the isolated Vaultwarden PostgreSQL under `vaultwarden`; separate
   secret and data.
5. Deploy `nextcloud-cache` and `paperless-cache` Valkey instances with
   `requirepass` from their own secrets; no published ports; distinct
   `maxmemory` policies; persistence per official guidance (cache workloads may
   use no persistence; document the choice).
6. Verify connectivity from a temporary client container attached to the same
   network; do not install a client in the app image.

```bash
# Example connectivity test from the owning account's namespace.
sudo -u podman podman run --rm --network backend-network \
  --secret nextcloud-postgres,type=mount,target=/run/secrets/pg \
  <verified-pg-client-image> \
  sh -c 'PGPASSWORD="$(cat /run/secrets/pg)" psql -h postgres -U nextcloud -d nextcloud -c "select 1"'
```

### Gate G3

- [ ] `pg_isready` healthy; PostgreSQL not reachable from the host or LAN.
- [ ] Each app role can connect only to its own database.
- [ ] `\du` shows no application using a superuser role.
- [ ] Valkey requires authentication (`NOAUTH` without the secret) and is not
      reachable from the host.
- [ ] Both Valkey instances are separate processes with separate data dirs.
- [ ] Restarting the units preserves data; `RequiresMountsFor` is effective.
- [ ] Database/cache passwords are only in Podman secrets.

**Rollback:** stop app units (none yet), remove the new containers and data
directories **only if they contain no data**; otherwise restore from the
initial dump.

---

## Phase 4 — Applications (one at a time)

Order (each is a separate gate; do not batch):

1. **Vaultwarden** (isolated account/DB/network)
2. **Nextcloud** (shared PG + nextcloud-cache)
3. **BentoPDF** (`bentopdf/bentopdf-simple`, port 8080)
4. **Jellyfin**
5. **Paperless-ngx** (shared PG + paperless-cache)
6. **Technitium** (rootful)

### Per-application procedure

1. **检查:** confirm image tag/digest, documented env vars, internal UID, ports,
   health endpoint, migration behavior, license/source.
2. **计划:** write/patch the Quadlet file and any app config; list the exact
   files, services and secrets touched.
3. **批准:** phase approval; if the app is public or rootful, explicit approval.
4. **实施:** deploy with the unit disabled first, then start; capture
   `journalctl` from the first start.
5. **验证:** login, core function, persistence across restart, network
   reachability, resource limits, logs, health check.
6. **记录:** version/digest, test evidence, rollback command.

### Gate G4 (per app)

- [ ] Unit reaches `active (running)` and stays up for 10 minutes.
- [ ] Health check reports healthy (or an equivalent endpoint check).
- [ ] Login works for the intended account; anonymous/unauthenticated access
      fails where required.
- [ ] Core feature works (see the per-app checklist in `CONTAINER.md` §11).
- [ ] Data written to the app survives `systemctl restart`.
- [ ] Only the documented port is published, on `127.0.0.1`.
- [ ] Memory/PID/CPU limits are applied (`systemctl show`, `podman inspect`).
- [ ] Logs are in journald and contain no secrets.
- [ ] No rootful container was introduced (except Technitium, explicitly).

Do not proceed to the next app until the current gate passes; a shared failure
(for example PostgreSQL permissions) must be fixed once and re-verified for all
already-deployed apps.

---

## Phase 5 — Edge, DNS and external access

**Goal:** one official hostname that works on LAN, Tailscale and (only where
approved) the Internet.

### Order (change-reachability order, with a second session open)

1. Build/install Caddy with the Cloudflare DNS module; validate config.
2. Configure split DNS on the host (NetworkManager + systemd-resolved).
3. Deploy Technitium zones/overrides; verify LAN resolution.
4. Start Caddy with LAN-only sites; verify HTTPS for every app on LAN.
5. Configure firewalld; verify nothing new is reachable from the Internet.
6. Configure Tunnel (Dashboard) with routes only to Caddy; start cloudflared.
7. Configure the Nextcloud Tunnel route (C1, no Access) and the BentoPDF route
   with Cloudflare Access.
8. Configure Tailscale Split DNS and ACL/Grants; verify tailnet access.
9. Verify the public matrix one hostname at a time.

### Gate G5

- [ ] `technitium.${DOMAIN}` admin reachable only through Caddy on LAN/Tailscale.
- [ ] Each `app.${DOMAIN}` resolves to the LAN IP on LAN, the Tailscale IP on the
      tailnet, and only approved names resolve publicly.
- [ ] No direct container port is reachable from LAN/Tailscale except Caddy's
      80/443 and Technitium's 53.
- [ ] cloudflared's only origin is `https://127.0.0.1:443` (or the documented
      loopback Caddy endpoint); no `http://localhost:<app-port>` route exists.
- [ ] Nextcloud is reachable publicly and logs in (C1, no Access).
- [ ] BentoPDF without an Access session is blocked; with a session it works.
- [ ] Vaultwarden, Jellyfin, Paperless, Grafana,
      Prometheus, Technitium and Cockpit are **not** publicly reachable.
- [ ] No TLS skip-verify; certificate chain validates for every hostname.
- [ ] The host still resolves external names via its external resolver.
- [ ] No DNS forwarding loop; Technitium restart recovers.
- [ ] Rollback: previous Caddyfile and firewall snapshot available.

---

## Phase 6 — Monitoring and alerting

1. Deploy/verify native exporters (listen on `${LAN_SERVER_IP}`, firewalled to
   `${MONITORING_SUBNET}`) and their unit hardening.
2. Deploy Prometheus with `prometheus.yml`, rule files and the alerting block.
3. Deploy Alertmanager with routes, receivers, inhibition and secrets.
4. Deploy Grafana with provisioned datasource and dashboards.
5. Test alerts **end to end**: fire a test alert, observe email and Telegram,
   verify resolution, verify Info is not pushed.
6. Load rules and validate with `promtool check rules` / `amtool check-config`.
7. Measure real memory/CPU; replace the resource plan with observed values.

### Gate G6

- [ ] Every target is `UP`; no unexpected `DOWN`.
- [ ] All rule files load; `promtool check rules` passes.
- [ ] `amtool check-config` passes; routes match labels correctly.
- [ ] Critical and Warning reach both channels; Resolved is delivered once.
- [ ] Info alerts are recorded only.
- [ ] Test alert was injected and cleaned up.
- [ ] node-exporter **does not** enable the systemd collector; textfile
      collector is active.
- [ ] podman-exporter: either works with the documented restricted socket or is
      explicitly disabled with the alternative recorded (pending).
- [ ] Prometheus retention (time + size) applied and verified by flags.

---

## Phase 7 — Backup and restore

1. Identify the cold disk by UUID; mount at `${COLD_BACKUP_MOUNTPOINT}`.
2. `restic init` (approval; creates an encrypted repo), store the password
   off-server.
3. Create the database dump job (logical, consistent), then the Restic job.
4. Test the **unmounted failure**: remove the disk, run the job, confirm it
   fails without writing to `/sda` or `/`.
5. Run a full backup; `restic check`.
6. Restore a sample into an isolated path; compare checksums.
7. Run the monthly restore drill per `backup-restore.md` §8.

### Gate G7

- [ ] Repository encrypted; password exists off-server and opens the repo.
- [ ] UUID + mount point + ext4 + free-space checks all enforced before backup.
- [ ] Missing/unmounted disk ⇒ non-zero exit and no fallback write.
- [ ] PostgreSQL dumps are consistent (not a raw `cp` of the data directory).
- [ ] All persistent services are covered; exclusions are documented.
- [ ] `restic check` passes; at least one restore drill succeeded.
- [ ] Timers are enabled and their last result is recorded.

---

## Phase 8 — Automation and documentation

1. Add the deployed configuration to the Ansible project (no secrets).
2. Make playbooks idempotent; run `--check` first, then apply.
3. Verify Git hygiene: `secret-scan.sh`, review staged diff, no real values.
4. Reconcile docs with the actual deployed state; update `verification.md`.
5. Record the service inventory, recovery procedures and troubleshooting
   evidence.

### Gate G8

- [ ] `ansible-playbook --check` reports no unexpected changes.
- [ ] A second `ansible-playbook` run is idempotent (`changed=0` for stable
      resources).
- [ ] `secret-scan.sh` passes on working tree and history.
- [ ] Documentation matches the live system (paths, ports, versions, units).
- [ ] Recovery runbooks were reviewed by the operator.

---

## Phase 9 — End-to-end acceptance

Execute `docs/acceptance.md` in full. Requirements:

- every service has already passed its own gate;
- a reboot test is performed and all units return;
- all access paths (LAN, Tailscale, public where approved) are tested from real
  clients, not just from the server;
- alert delivery is tested again after the reboot;
- a backup runs and a restore drill is scheduled.

**Gate G9:** every hard gate is checked with evidence; anything failed is marked
failed, never "basically works". The project is not "complete" while an
unresolved **Pending** item remains in a gate.

---

## 2. Stop conditions

Stop immediately and report when:

- an observed UUID/filesystem/mount differs from the recorded baseline;
- a command would be destructive and approval is not explicit;
- the same failure persists after two fix attempts (do not keep changing a
  production system);
- a secret would be printed, logged, or written to Git;
- a public route would be created for a service not in the exposure matrix;
- an application requires a newer dependency than the approved baseline;
- the user asks for a behavior that contradicts the baseline.

Report format: **what was observed**, **what was planned**, **what was
approved**, **what was changed**, **how it was verified**, **how to roll back**,
**what remains open**.
