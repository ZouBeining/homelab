# Manual Runbook: Reading the Docs and Executing the Deployment

> **Audience:** the human operator (or an AI agent working under human
> approval). This is the "start here" guide. It does not replace
> `docs/deployment.md` (the formal phase contract) or `docs/acceptance.md`
> (evidence).
>
> **Hard rule:** the server already exists. Nothing in this runbook authorizes
> partitioning, formatting, deleting data, or publishing a new service without
> the matching decision and approval.

---

## 1. How to read the documentation

### 1.1 First pass (30-60 minutes, no commands)

Read in this order:

1. [`README.md`](../README.md) — what exists, service inventory, public matrix,
   open items.
2. [`architecture.md`](architecture.md) — trust boundaries, data flows, naming,
   ports, systemd semantics.
3. [`storage.md`](storage.md) — what must never be touched and how to verify it.
4. [`security.md`](security.md) — identity, permissions, secrets, firewall,
   exposure rules.
5. [`deployment.md`](deployment.md) — Phase 0-9, approval matrix, stop
   conditions.
6. [`acceptance.md`](acceptance.md) — what "done" means; every item is `not run`
   until evidence exists.

Do **not** start executing during the first pass.

### 1.2 The decision record

- [`conflicts.md`](conflicts.md) §3 contains the user decisions (C1, C2, C3, C6,
  C8, C12) and the remaining open items.
- Decisions already made:
  - C1: Nextcloud **is published** through the Tunnel, without Cloudflare Access.
  - C2: **single `network` account** for Caddy + cloudflared.
  - C3: BentoPDF image namespace `bentopdf/bentopdf-simple`, port `8080`.
  - C6: PostgreSQL **18**.
  - C8: monitoring services use **`monitoring-network`**.
  - C12: Tunnel **supports** the origin server name (HTTPS origin).
- Anything marked **Pending** or `${...}` is not a decision. Do not invent it.

### 1.3 Status labels

Every important statement uses: **Confirmed**, **To be check from server**,
**To be provided by user**, **To be checked from docs**, **Advice**, **Pending**.
If a value is still `${LIKE_THIS}`, the phase that needs it is blocked.

### 1.4 Per-phase reading

| Before you... | Read |
|---|---|
| run any command | `deployment.md` §0-§1, `storage.md` §1 |
| touch disks/mounts | `storage.md` §1, §6 |
| create accounts/directories | `security.md` §2-§3, `storage.md` §3 |
| write `storage.conf` | `storage.md` §4 |
| add Quadlet files/secrets | `CONTAINER.md` §3-§6, `security.md` §4 |
| deploy an application | the app section in `CONTAINER.md` §7 + `NETWORK.md` for its exposure |
| change DNS/Tunnel/Caddy/firewall | `NETWORK.md` §3-§12 |
| change monitoring | `monitoring.md` |
| upgrade/rollback | `maintenance.md` |
| back up/restore | `backup-restore.md` |
| fix a failure | `troubleshooting.md` |

---

## 2. Reading the repository layout

```text
README.md                 project entry
docs/                     design + procedures + gates
  deployment.md           execute this order
  acceptance.md           record evidence here
  variables.md            collect every missing value here
  conflicts.md            decisions and contradictions
  verification.md         official sources + open U-items
config/                   files INSTALL.md copies verbatim
configs/                  deployment templates (render before use)
scripts/                  checks, secrets, backup, acceptance
```

`configs/` is **not** copied directly. `${...}` placeholders are rendered first.
`config/` is for the host-install files referenced by `docs/INSTALL.md`.

---

## 3. Before you start (preparation)

Prepare:

- physical console or iDRAC-like access (the laptop is the server);
- a second SSH session for every network/SSH/firewall change;
- the domain and Cloudflare zone access;
- the Tailscale account and Android device;
- the 1 TB cold backup disk;
- a handwritten notebook for credentials (no KeePassXC);
- a maintenance window for the first run.

Do **not** proceed if:

- the disk layout/UUIDs cannot be confirmed;
- a destructive step has no explicit approval;
- `${SDA_UUID}` / `${DOMAIN}` / account IDs are still unknown;
- BentoPDF's Docker Hub namespace does not return the expected image (U1).

---

## 4. Manual execution

The formal gates are in `deployment.md`. This section is the practical order.

### Phase 0 — read-only inspection

```bash
cd ~/homelab            # wherever this repository is checked out
chmod +x scripts/*.sh scripts/lib/guards.sh
sudo scripts/preflight.sh | tee ~/homelab-preflight-$(date +%F).log
```

Fill `docs/variables.md` from the output:

- `SDA_UUID`, `SDB_UUID`, LAN IP/subnet, router IP, admin UID/GID;
- `getent passwd`, `/etc/subuid`, `/etc/subgid`, current `firewall-cmd`;
- `lsblk`, `findmnt`, `btrfs subvolume list`, `snapper list`.

Record the pre-change state. **Stop** if the layout differs from
`HANDOVER.md`/`INSTALL.md`.

### Phase 1 — accounts and directories

> Rootless Podman commands need the account's runtime directory. The helper
> scripts set it automatically; for manual commands use:
> `sudo -u podman env XDG_RUNTIME_DIR=/run/user/$(id -u podman) podman ...`
> (and the same for the Vaultwarden account).

1. Decide unused system UIDs/GIDs and record them (`security.md` §2.2).
2. Create accounts with explicit IDs; add non-overlapping subuid/subgid:
   ```bash
   sudo useradd --system --uid "${PODMAN_UID}" --gid "${PODMAN_GID}" \
     --home-dir /var/lib/podman --create-home --shell /usr/sbin/nologin podman
   sudo useradd --system --uid "${VAULTWARDEN_UID}" --gid "${VAULTWARDEN_GID}" \
     --home-dir /var/lib/nextcloud --create-home --shell /usr/sbin/nologin nextcloud
   sudo useradd --system --uid "${NETWORK_UID}" --gid "${NETWORK_GID}" \
     --home-dir /var/lib/network --create-home --shell /usr/sbin/nologin network
   sudo usermod --add-subuids "${PODMAN_SUBUID_RANGE}" --add-subgids "${PODMAN_SUBGID_RANGE}" podman
   sudo usermod --add-subuids "${VAULTWARDEN_SUBUID_RANGE}" --add-subgids "${VAULTWARDEN_SUBGID_RANGE}" nextcloud
   sudo loginctl enable-linger podman nextcloud
   sudo -u podman podman unshare cat /proc/self/uid_map
   ```
3. Create `/sda` directories (`storage.md` §2) with `install -d -o ... -m ...`.
4. Configure each rootless `~/.config/containers/storage.conf`.
5. Verify with `id`, `findmnt /sda`, `stat`.

Checkpoint: `docs/acceptance.md` G1. Do not continue if ownership is wrong.

### Phase 2 — Podman/Quadlet foundation

1. Create the live env file:
   ```bash
   sudo install -m 0640 -o root -g root configs/env.example /sda/appdata/homelab.env
   sudo -e /sda/appdata/homelab.env    # fill ALL ${...}; no secrets
   ```
2. Render:
   ```bash
   sudo scripts/render-configs.sh --env /sda/appdata/homelab.env \
     --out /sda/appdata/render --strict
   ```
   Review the output; unresolved `${...}` must be fixed first.
3. Create the secrets:
   ```bash
   sudo scripts/create-secrets.sh
   sudo -u podman podman secret ls
   sudo -u nextcloud podman secret ls
   sudo podman secret ls
   ```
4. Install Quadlet files manually (or use the Ansible project once Phase 8 is
   reached): copy `render/quadlet/podman/*` to the `podman`
   account's `~/.config/containers/systemd/`, `render/quadlet/nextcloud/*` to the
   Vaultwarden account's `~/.config/containers/systemd/`, `render/quadlet/rootful/*` to
   `/etc/containers/systemd/`, then:
   ```bash
   sudo -u podman systemctl --user daemon-reload
   sudo -u nextcloud systemctl --user daemon-reload
   sudo systemctl daemon-reload
   ```
   Check generated units with `systemctl --user cat <unit>`.
5. Keep containers stopped until Phase 3/4.

Checkpoint: G2.

### Phase 3 — PostgreSQL and Valkey

1. Create `provision.sql` and Valkey scripts in their appdata paths
   (`configs/README.md` mapping).
2. Start `postgres` (podman user), then `nextcloud-cache`,
   `paperless-cache`.
3. Verify `pg_isready`, `\du`, `\l`, Valkey `AUTH`.
4. Start `nextcloud-postgres` (Vaultwarden user) separately.
5. Do not expose any database port.

Checkpoint: G3.

### Phase 4 — applications, one at a time

Order: Vaultwarden → Nextcloud → BentoPDF → Jellyfin → Paperless-ngx →
Technitium.

For each:

1. Pull the pinned image; record tag + digest.
2. Install the unit; `daemon-reload`; start.
3. Health, login, core function, restart persistence, limits, logs.
4. Record the gate in `acceptance.md` before moving on.

Special first-run steps:

- Vaultwarden: temporarily enable signups, create the user, close signups,
  restart, verify `/admin` is unavailable and no `ADMIN_TOKEN` exists.
- Paperless: create the admin account yourself; OCR test with Chinese + English.
- BentoPDF: confirm the image namespace; Access is added in Phase 5.
- Technitium: rootful; admin password secret; no DHCP.

Checkpoint: G4 per app.

### Phase 5 — Caddy, DNS, Tunnel, Access, Tailscale

1. Build/install Caddy with the Cloudflare DNS module; `caddy validate`.
2. Install `/etc/caddy/env` and `/etc/caddy/Caddyfile`; start Caddy.
3. Configure host split DNS (`configs/network/`), Technitium zones/overrides.
4. Create the Tunnel in the Dashboard; token in
   `/etc/cloudflared/cloudflared.env`; start cloudflared.
5. Add routes:
   - `nextcloud.${DOMAIN}` → `https://127.0.0.1:443`, origin server
     name same hostname, **no Access** (C1);
   - `bentopdf.${DOMAIN}` → same origin, **Access required**.
6. Configure Cloudflare Access for BentoPDF only.
7. Firewall: `sudo scripts/firewall.sh --dry-run`, review, then apply.
8. Tailscale console: split DNS + ACL; test a tailnet client.

Checkpoint: G5. Test from mobile data: Nextcloud works, BentoPDF asks for
Access, everything else is blocked.

### Phase 6 — monitoring

1. Install native exporters; bind `${LAN_SERVER_IP}`; firewall zone
   `homelab-monitoring`.
2. Start `monitoring-network`, then Prometheus, Alertmanager, Grafana,
   postgres_exporter.
3. Validate:
   ```bash
   promtool check config /sda/appdata/prometheus/config/prometheus.yml
   promtool check rules /sda/appdata/prometheus/config/rules/*.yml
   amtool check-config /sda/appdata/alertmanager/alertmanager.yml
   curl -s http://127.0.0.1:19090/-/ready
   ```
4. Send a test alert; verify email + Telegram, resolution, Info suppression,
   inhibition.

Checkpoint: G6.

### Phase 7 — backup

1. Attach the cold disk; record its UUID; mount at
   `${COLD_BACKUP_MOUNTPOINT}`.
2. `restic init`; hand-copy the password off-server.
3. Install the backup script/units; run `sudo /usr/local/sbin/homelab-backup`.
4. Test the unmounted failure (must exit non-zero and write nothing to `/sda`).
5. Run a restore drill with `scripts/restore-drill.sh`.

Checkpoint: G7.

### Phase 8 — automation and docs

1. Fill `configs/ansible/host_vars/homelab.yml`; run `--check --diff`, review,
   then apply.
2. Run `scripts/secret-scan.sh`; review `git diff --cached`.
3. Update `docs/verification.md` with actual tags/digests.

Checkpoint: G8.

### Phase 9 — end-to-end acceptance

Work through `docs/acceptance.md` in full, including reboot, LAN/Tailscale/public
paths, a real backup/restore, and alert delivery. Do not mark a gate `pass`
without evidence.

---

## 5. Where to record what

| Thing | Where |
|---|---|
| Observed values (UUID, IP, UID) | `docs/variables.md` |
| Decisions | `docs/conflicts.md` §3 |
| Gate evidence | `docs/acceptance.md` |
| Version/digest/source | `docs/verification.md` |
| Change/rollback record | `docs/maintenance.md` §10 template |
| Incident | `docs/troubleshooting.md` §26 template |

---

## 6. Common pitfalls

- Running `render-configs.sh` with an unfilled env file; unresolved `${...}`
  remain and units start with literal placeholders.
- Forgetting `daemon-reload`; generated units are stale or missing.
- Created a Podman secret as root but the container runs as `podman`/the
  Vaultwarden account (per-user stores).
- Publishing a container on `0.0.0.0` instead of `127.0.0.1`.
- Pointing the Tunnel at a container port instead of Caddy.
- Adding a public hostname without adding it to the Caddyfile / public matrix.
- Trusting a container's health check as "ready" when the database is still
  starting; use readiness tests.
- Forgetting the cold-disk UUID check and writing a backup to `/sda`.
- Marking a gate `pass` without a command/output.
