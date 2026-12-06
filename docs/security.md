# Security Model

> **Status:** security boundaries are **Confirmed** by the baseline. Concrete
> UID/GID numbers, tokens and fingerprints are **To be check from server** or
> **To be provided by user**. This document defines *how* each boundary is
> enforced and verified; it does not assert that any control has been applied.

---

## 1. Trust boundaries and threat model

Assumed adversaries and failures:

| Threat | Boundary that must hold |
|---|---|
| Internet attacker reaching an application directly | firewalld default-deny; only 80/443 open; Tunnel outbound-only; no published DB port |
| Internet attacker reaching BentoPDF | Cloudflare Access deny-by-default in front of the Tunnel route |
| LAN device with no credentials | reverse-proxy authentication in each app; no anonymous Vaultwarden; Cockpit restricted by source |
| Compromised ordinary container | rootless user namespace; no `/sda` mount; no Podman socket; no host network |
| Compromised Nextcloud/Paperless | cannot read Vaultwarden data or secrets (different account, network, store) |
| Stolen `podman` account | cannot read `/etc`, `/var/lib`, another account's store, or the cold disk |
| Stolen rootful container | Technitium only; its blast radius is the whole host → its image/config must be minimal and pinned |
| Leaked repository (Git) | no secrets ever committed; scanning + `.gitignore` + review |
| Laptop theft | handwritten credentials are the root of trust and are **not** on the server or in Git |
| Backup disk theft/loss | Restic repository is encrypted; password is hand-copied |
| Ransomware/corruption on the server | Snapper covers system rollback; Restic covers data; neither is a substitute for the other |

Explicitly out of scope: a compromised `root`, hardware attacks, a malicious
Cloudflare account, supply-chain compromise of an image **before** the version
pin, and physical access without disk encryption (LUKS is intentionally not
introduced).

---

## 2. Accounts

### 2.1 Account inventory

| Account | Type | Purpose | Login | sudo |
|---|---|---|---|---|
| `root` | system | recovery only | no remote password login | n/a |
| `admin` | human | system administration, Ansible, review | SSH key only | yes (`wheel`), full |
| `podman` | system | ordinary rootless containers, shared PG, caches, monitoring | no shell login | no |
| `vaultwarden` | system | isolated Vaultwarden stack | no shell login | no |
| `network` | system | Caddy + cloudflared natively | no shell login | no |
| `caddy` | system (optional mode) | Caddy only, if decision C2 splits accounts | no | no |
| `cloudflared` | system (optional mode) | cloudflared only, if decision C2 splits accounts | no | no |
| `node_exporter`, `blackbox_exporter`, `systemd_exporter`, `postgres_exporter` | system | one exporter each | no | no |
| `smartctl_exporter` | root (unit user) | needs raw disk access | no | n/a |
| `podman_exporter` | system (pending) | reads one Podman socket | no | no |
| `restic` | **not created** | see §2.4 | — | — |

`admin` never runs ordinary containers; containers never run as `admin`.

### 2.2 UID/GID allocation rule

The baseline forbids guessing UIDs/GIDs. Allocation is therefore a recorded
decision, made once:

1. Read the current range: `grep -E '^(UID|GID)_(MIN|MAX)|^SYS_(UID|GID)_(MIN|MAX)' /etc/login.defs`.
2. List used IDs plus subordinate ranges:
   ```bash
   getent passwd | awk -F: '{print $3, $1}' | sort -n
   getent group  | awk -F: '{print $3, $1}' | sort -n
   cat /etc/subuid /etc/subgid
   ```
3. Pick unused **system-range** IDs, one pair per account, and record them in
   `docs/variables.md` (`PODMAN_UID`, `VAULTWARDEN_UID`, `NETWORK_UID`,
   `ADMIN_UID`, ...). If an account already exists, its ID must be reused, not
   renumbered.
4. Create with explicit IDs so they are reproducible:
   ```bash
   sudo useradd --system --uid "${PODMAN_UID}" --gid "${PODMAN_GID}" \
        --home-dir /var/lib/podman --create-home --shell /usr/sbin/nologin podman
   ```
5. Verify: `id podman`, `getent passwd podman`, `stat -c '%u:%g' /sda/appdata/...`.

A collision or a reused ID is a **hard stop**. Changing an existing service
account's UID after files exist is a destructive migration and requires
approval.

### 2.3 subordinate UID/GID ranges (rootless)

Each rootless account needs a unique subuid and subgid range:

```bash
grep -E '^(podman|vaultwarden):' /etc/subuid /etc/subgid
sudo usermod --add-subuids ${PODMAN_SUBUID_RANGE} --add-subgids ${PODMAN_SUBGID_RANGE} podman
sudo usermod --add-subuids ${VAULTWARDEN_SUBUID_RANGE} --add-subgids ${VAULTWARDEN_SUBGID_RANGE} vaultwarden
sudo -u podman podman unshare cat /proc/self/uid_map
sudo -u podman podman unshare cat /proc/self/gid_map
```

Requirements:

- the two ranges must **not overlap** (`/etc/subuid` and `/etc/subgid`);
- the default range must be large enough for image layers (≥ 65536);
- re-login (or user-manager restart) is required after changing subuid/subgid;
- `newuidmap`/`newgidmap` must be installed and setuid-root (provided by
  `shadow` on Arch) — verify with `command -v newuidmap` and
  `ls -l /usr/bin/newuidmap`.

The exact range values are **To be provided by user** and recorded in
`variables.md`; they are never inferred from this document.

### 2.4 Why there is no `restic` account

Restic must read root-owned `/etc`, `/var/lib/caddy`, all appdata and the
database dump staging area. A dedicated unprivileged account would need broad
ACLs or group memberships, which is a **larger** privilege surface than a
hardened root unit. Therefore:

- `restic-backup.service` runs as `root` with strict sandboxing
  (`ProtectSystem=strict`, `ProtectHome=read-only`, `PrivateTmp=yes`,
  `ReadWritePaths=` only the cold-disk mount and the dump staging directory);
- the cold disk is mounted only for the backup window and is `root:root 0700`;
- the Restic password is read from `/etc/restic/repository-key` (mode `0600`);
- no shell is available to any backup account because none exists.

If the user later requires a dedicated account, the decision must be recorded
in `conflicts.md` and the ACL design approved first.

---

## 3. Identity and permission model

### 3.1 Service mapping

| Service | Host account | Host appdata owner (mapped) | Container user | Published port |
|---|---|---|---|---|
| Vaultwarden | `vaultwarden` | `${VAULTWARDEN_UID}` | image default (verify) | 127.0.0.1 only |
| Vaultwarden PostgreSQL | `vaultwarden` | mapped 999:999 | 999:999 | none |
| Nextcloud | `podman` | mapped www-data (33) | image default | 127.0.0.1 only |
| PostgreSQL (shared) | `podman` | mapped 999:999 | 999:999 | none |
| Valkey × 2 | `podman` | mapped valkey UID (verify) | image default | none |
| Paperless-ngx | `podman` | mapped UID `${PAPERLESS_UID}` | image default | 127.0.0.1 only |
| Jellyfin | `podman` | mapped UID `${JELLYFIN_UID}` | image default | 127.0.0.1 only |
| BentoPDF | `podman` | mapped UID (verify) | image default | 127.0.0.1 only |
| Technitium | root | root (no user namespace) | root (rootful) | 53 + 127.0.0.1:15380 |
| Prometheus / Grafana / Alertmanager | `podman` | mapped image UID | image default | `monitoring-network` + loopback-published UIs |
| Caddy | `network` | `${CADDY_UID}` | native | 80/443 |
| cloudflared | `network` | `${CLOUDFLARED_UID}` | native | none (outbound) |
| Exporters | dedicated | n/a | native | `${LAN_SERVER_IP}`, firewalled to `${MONITORING_SUBNET}` |

Internal container UIDs must be read from the image documentation or
`podman inspect <image>`; they are **To be checked from docs/server**, never
guessed. Mapping is done with `podman unshare chown` as shown in
`storage.md` §3.1.

### 3.2 File permission rules

- appdata: `0750` for shared-owner services, `0700` for Vaultwarden.
- user data: `0750`; no world-readable documents.
- Secrets/tokens on disk: `0600` (root) or `0640 root:<service group>`.
- `/etc/caddy`, `/etc/cloudflared`: `0750` directories; config `0640`.
- No `chmod -R 777`, no `chown -R` from `/`, no ACLs that grant other accounts
  read access to appdata without a recorded decision.

### 3.3 SELinux / AppArmor

Arch Linux does not enforce SELinux by default. SELinux labels are therefore
**not applicable unless** `getenforce` reports `Enforcing`. If it does, the
container units need the correct `SecurityLabelDisable=`/`:Z` mount behavior and
this section must be extended before deployment. AppArmor is likewise optional;
the design must not claim confinement that is not installed.

Verify:

```bash
getenforce 2>/dev/null || echo "SELinux not installed"
sudo aa-status 2>/dev/null | head || echo "AppArmor not installed"
```

---

## 4. Secrets

### 4.1 Complete secret inventory

Names follow `<service>-<purpose>`; PostgreSQL names contain `postgres`; no
`-password` suffix. Values are never in Git.

| Secret name | Created as | Consumer | Value owner | Rotation |
|---|---|---|---|---|
| `postgres-admin` | `podman` user | provisioning only (psql as superuser) | generated | yearly / on suspicion |
| `postgres-monitoring` | `podman` user | read-only `monitoring` role | generated | yearly |
| `postgres-exporter` | `podman` user | postgres_exporter DSN | generated | yearly |
| `nextcloud-postgres` | `podman` user | Nextcloud | generated | yearly |
| `paperless-ngx-postgres` | `podman` user | Paperless-ngx | generated | yearly |
| `vaultwarden-postgres` | `vaultwarden` user | isolated PostgreSQL password | generated | yearly |
| `vaultwarden-postgres-url` | `vaultwarden` user | Vaultwarden `DATABASE_URL_FILE` | derived from the password | with the password |
| `nextcloud-valkey` | `podman` user | Nextcloud | generated | yearly |
| `paperless-ngx-valkey` | `podman` user | Paperless-ngx | generated | yearly |
| `nextcloud-smtp` | `podman` user | Nextcloud | Cloudflare Email Sending token | on token rotation |
| `paperless-ngx-smtp` | `podman` user | Paperless-ngx | Cloudflare Email Sending token (separate token recommended) | on token rotation |
| `vaultwarden-smtp` | `vaultwarden` user | Vaultwarden | Cloudflare Email Sending token (separate token recommended) | on token rotation |
| `alertmanager-smtp` | `podman` user | Alertmanager | Cloudflare Email Sending token (separate token) | on token rotation |
| `paperless-ngx-secret-key` | `podman` user | Paperless-ngx | generated | never (breaks encrypted data) |
| `grafana-admin` | `podman` user | Grafana admin login | **user-chosen** | on demand |
| `grafana-secret-key` | `podman` user | Grafana session signing | generated | on compromise |
| `cloudflare-tunnel` | system file | cloudflared | Cloudflare Dashboard | on token rotation |
| `cloudflare-dns` | system file | Caddy DNS-01 | Cloudflare Dashboard | on token rotation |
| `telegram-bot` | `podman` user | Alertmanager | BotFather | on compromise |
| `telegram-chat` | `podman` user | Alertmanager | user-supplied numeric chat ID | on change |
| `technitium-admin` | rootful store | Technitium | **user-chosen** | on demand |
| `restic-repository` | system file | Restic | generated, **hand-copied** | on compromise (re-init repo) |
| `ntfy-auth` | `podman` user (disabled) | ntfy | **user-chosen** | on demand |

Dedicated SMTP tokens per service are recommended even though the current
account is single-user. If the user chooses one token for multiple services, the
**Secret names remain separate** and the reuse is documented.

**Forbidden:** `ADMIN_TOKEN` for Vaultwarden, any reuse of the Cloudflare DNS
token as an SMTP token, database superuser credentials in an application, a
secret value in a unit file, a shell argument, a log line, or a Git commit.

### 4.2 Creation procedure (never prints the value)

```bash
# Rootless secrets must be created by the owning account so the store is correct.
sudo -u podman bash -c 'openssl rand -hex 32 | podman secret create nextcloud-postgres -'
sudo -u vaultwarden bash -c 'openssl rand -hex 32 | podman secret create vaultwarden-postgres -'
# The Vaultwarden URL secret is derived from the same password:
# printf 'postgresql://vaultwarden:%s@vaultwarden-postgres:5432/vaultwarden' "$pw" | \
#   sudo -u vaultwarden podman secret create vaultwarden-postgres-url -

# User-chosen secrets (admin logins): read silently, never echo.
read -rs -p 'Grafana admin password: ' GRAFANA_PW; printf '%s' "$GRAFANA_PW" | \
  sudo -u podman podman secret create grafana-admin -
unset GRAFANA_PW

# Verify existence only; do not print values.
sudo -u podman podman secret ls
```

Rules:

- `openssl rand -hex 32` for generated passwords; one distinct value per secret.
- No password in a command argument (`podman secret create name value` is
  forbidden; the value goes through stdin).
- No `set -x` around secret handling; no `history` exposure; use a private
  `umask 077`.
- The user's own Vaultwarden/Nextcloud/Paperless account passwords and every
  administrator password are **set by the user**, never auto-generated into a
  black box the user cannot recover.
- Deleting and recreating a secret requires restarting the consumer and is a
  recorded change.

### 4.3 Secret consumption rules

Preference order:

1. `secret` mounted as a file (`type=mount`, explicit `target=`) + an
   application-supported `*_FILE` environment variable;
2. a supported file path in the application config (e.g. Alertmanager
   `smtp_auth_password_file`) mounted from a secret;
3. Podman's environment injection (`type=env`) **only** where the application
   has no file option, with the limitation documented (the value is visible in
   the container's process environment to root/the owning user).

Whether a `_FILE` variable is truly supported is **To be checked from docs**
for each application and recorded in `verification.md`. An unsupported
`_FILE` variable is not "close enough": the application starts with a literal
path as its password and fails later.

Rootless Podman secrets are scoped to the owning user; a secret created by root
is not visible to `podman`. Rootful Technitium has its own store. This is
verified, not assumed:

```bash
sudo -u podman podman secret ls
sudo -u vaultwarden podman secret ls
sudo podman secret ls
```

### 4.4 Credential custody (handwritten, off-server)

The user keeps handwritten copies, in at least two physically separate places,
of:

| Credential | Why it must survive the server |
|---|---|
| `root` and `admin` account passwords | rebuild/login when keys are lost |
| Restic repository password | without it the encrypted repository is unrecoverable |
| Cloudflare account recovery codes / 2FA backup | Tunnel, DNS, Access, Email |
| Cloudflare Tunnel token | re-registering the tunnel |
| Cloudflare DNS API token (or the procedure to mint it) | certificate issuance |
| Cloudflare Email Sending token (or mint procedure) | notifications |
| Telegram Bot token and chat ID | alert channel recovery |
| PostgreSQL superuser password | disaster restore |
| Application administrator accounts | Vaultwarden/Nextcloud/Paperless/Grafana |
| LUKS/encryption recovery key | **not applicable** — no disk encryption is introduced |

No password manager (including KeePassXC) is used. Credentials are never
committed, never stored only on the server, and never sent through chat.

---

## 5. Network exposure and firewall

### 5.1 Exposure rules

- One Caddy listener owns 80/443; containers publish only on `127.0.0.1`.
- No database/cache/Podman API/exporters/Technitium admin/Prometheus/Cockpit is
  reachable from the Internet.
- The public matrix in `README.md` §5 is a hard gate; Cloudflare Access is
  required for BentoPDF and only protects Cloudflare traffic. Nextcloud is
  published without Access by decision C1 and relies on its own login and
  brute-force controls.
- Tunnel is outbound-only; no router port-forwarding exists for it.
- SSH is key-only, LAN/Tailscale only.

### 5.2 firewalld design

Zones (names are local to this host):

| Zone | Members | Allowed inbound |
|---|---|---|
| `drop` (default) | everything unmatched | none |
| `homelab-lan` | source `${LAN_SUBNET}` | 22, 53, 80, 443, 9090 (Cockpit) |
| `homelab-tailscale` | interface `tailscale0` | 22, 53, 80, 443, 9090 |
| `homelab-monitoring` | source `${MONITORING_SUBNET}` | 9100, 9115, 9558, 9633, 9882 (exporters only) |
| `trusted` (loopback only) | `lo` | all (local) |
| `podman` (if rootful publishes) | podman bridge interfaces | only the published port |

Commands (idempotent; run with approval in Phase 5):

```bash
sudo firewall-cmd --permanent --new-zone=homelab-lan
sudo firewall-cmd --permanent --new-zone=homelab-tailscale
sudo firewall-cmd --permanent --zone=homelab-lan --add-source="${LAN_SUBNET}"
sudo firewall-cmd --permanent --zone=homelab-lan --add-service=ssh
sudo firewall-cmd --permanent --zone=homelab-lan --add-service=dns
sudo firewall-cmd --permanent --zone=homelab-lan --add-service=http
sudo firewall-cmd --permanent --zone=homelab-lan --add-service=https
sudo firewall-cmd --permanent --zone=homelab-lan --add-port=9090/tcp
sudo firewall-cmd --permanent --zone=homelab-tailscale --add-interface=tailscale0
# ... same services/ports for the tailscale zone ...
sudo firewall-cmd --permanent --new-zone=homelab-monitoring
sudo firewall-cmd --permanent --zone=homelab-monitoring --add-source="${MONITORING_SUBNET}"
for p in 9100 9115 9558 9633 9882; do
  sudo firewall-cmd --permanent --zone=homelab-monitoring --add-port="${p}/tcp"
done
sudo firewall-cmd --permanent --set-default-zone=drop
sudo firewall-cmd --reload
sudo firewall-cmd --list-all-zones
sudo firewall-cmd --get-active-zones
```

Docker/Podman may add their own iptables/nftables rules for rootful published
ports; these must be inspected and, where they bypass firewalld, constrained to
the LAN address. Application containers do not publish to non-loopback in this
design; native exporters bind `${LAN_SERVER_IP}` and are restricted by the
monitoring source zone.

Verification (read-only):

```bash
ss -lntup
sudo firewall-cmd --list-all-zones
sudo nft list ruleset | head -200   # or iptables-save
```

A listener on `0.0.0.0` that is not Caddy, SSH, Cockpit or Technitium DNS is a
finding, not an accepted state.

### 5.3 TLS

- Public certificates: Caddy automatic HTTPS with **DNS-01** via the Cloudflare
  provider; the API token has only the zone-scoped permissions required by the
  provider (see `verification.md`).
- No global `tls_insecure_skip_verify` / `InsecureSkipVerify` anywhere. If the
  Tunnel origin is `https://127.0.0.1:443`, the origin certificate is validated
  against the public CA and the SNI is the real hostname.
- LAN/Tailscale clients validate the same public certificate. No private CA is
  introduced in the initial design.
- TLS versions/protocols follow Caddy defaults; weak ciphers are not enabled.

### 5.4 Podman API and podman-exporter (Pending)

`podman-exporter` needs the Podman API socket. The official Podman security
documentation states that the API grants full Podman functionality with no
ability to limit or audit access; a read-only bind mount of a Unix socket does
**not** make the API read-only. Therefore:

- the socket is never exposed over TCP;
- the exporter socket is the **rootless** `$XDG_RUNTIME_DIR/podman/podman.sock`
  of `podman` (not root's), and only if the resulting exposure is acceptable;
- the exporter runs as an account that can read that socket and nothing else;
- an `:ro` mount is not presented as a security control;
- if a least-privilege arrangement cannot be demonstrated, the documented
  alternative is to **not enable** podman-exporter and to monitor container
  state via `systemd_exporter`/`node_exporter` textfile metrics instead.

The decision, the tested configuration and the residual risk are recorded in
`monitoring.md` and `acceptance.md`.

---

## 6. Application-specific security rules

### 6.1 Vaultwarden

- `DOMAIN=https://vaultwarden.${DOMAIN}`; registration closed after the first
  account; `/admin` disabled by **not setting** `ADMIN_TOKEN`; verify
  `config.json` has no `admin_token`; Web Vault UI retained.
- Never published through the Tunnel; LAN/Tailscale only.
- SMTP credentials via secret; no token in the unit.

### 6.2 Nextcloud

- Trusted domains = the official hostname only (plus explicitly approved
  additions); trusted proxies = only Caddy's observed source address; HTTPS and
  overwrite URL configured; CSRF protection not disabled.
- **Published** through Caddy and the Tunnel without Cloudflare Access (C1).
  The route still goes through Caddy; large-upload limits and brute-force
  behaviour are tested. Access is deliberately not used.

### 6.3 BentoPDF

- Public route requires Cloudflare Access; Access is deny-by-default.
- Rate limiting and request body/resource limits at Caddy; container memory and
  PID limits; no shell.
- Evaluate abuse risk and log volume; rotate the Access policy if abused.

### 6.4 Technitium

- Rootful exception; only port 53 exposed beyond loopback, admin only on
  loopback behind Caddy; no recursion open to the Internet; router DHCP remains
  authoritative; no public route.

### 6.5 Cockpit

- LAN/Tailscale only, source-restricted, administrator account, no public route.
- Prefer a dedicated sudo-capable login; never share the `admin` password.

---

## 7. Git and supply-chain hygiene

### 7.1 Never commit

`*.env` (except `env.example`), real tokens, passwords, private keys, Restic
password, Cloudflare tokens, Telegram tokens, database dumps, user data,
`/etc` copies containing secrets, `.git` hooks with credentials, `*.pem`,
`*.key`, `id_*`, `authorized_keys`.

### 7.2 Controls

- `configs/.gitignore` plus the repository-level `.gitignore`.
- `scripts/secret-scan.sh` must run before every commit; it scans the working
  tree **and** the staged diff, and fails on high-confidence patterns.
- `git diff --cached` review before commit; no `git add -A` without review.
- Container images are pinned by tag/digest in Git; `latest` is only allowed for
  services whose baseline policy permits it, and still requires backup +
  verification + rollback.
- Caddy is built from the official module set with a recorded version; the
  binary is not downloaded from an unofficial source.

### 7.3 Verification

```bash
git status --short
./scripts/secret-scan.sh
git log --all -p -- . | ./scripts/secret-scan.sh --stdin   # history scan
```

If a secret was ever committed, it is **rotated**, not just removed: removing
the line does not remove it from history or from clones.

---

## 8. SSH and host hardening

`docs/INSTALL.md` requires `config/etc/ssh/sshd_config.d/10-hardening.conf`.
That file is shipped in this repository. It must:

- disable password and keyboard-interactive authentication;
- disable root login;
- allow only the `admin` account (and optionally a future automation account)
  with public keys;
- keep the host keys and the existing `authorized_keys` untouched.

Verify:

```bash
sudo sshd -t
sudo sshd -T | grep -E '^(permitrootlogin|passwordauthentication|pubkeyauthentication|allowusers)'
sudo systemctl reload sshd
```

Do not lock out the only key. Test a **second** session before closing the
first, and keep the physical console available.

---

## 9. Security acceptance gates

- [ ] `getent passwd` shows distinct, documented UIDs for every service account.
- [ ] subuid/subgid ranges exist, do not overlap, and map inside containers.
- [ ] No appdata path is `0777` or owned by the wrong account.
- [ ] `podman secret ls` per user lists exactly the intended secrets.
- [ ] No secret appears in `git grep -I`, `history`, unit files, or logs.
- [ ] Vaultwarden: signup disabled, `/admin` unavailable, no `ADMIN_TOKEN`.
- [ ] Public exposure matches the matrix; unauthenticated BentoPDF is blocked.
- [ ] PostgreSQL/Valkey expose no host port; `ss -lntup` confirms.
- [ ] Podman API has no TCP listener; podman-exporter decision recorded.
- [ ] firewalld default zone is `drop`; only documented ports are open.
- [ ] Every TLS endpoint validates certificates; no skip-verify anywhere.
- [ ] BentoPDF route is protected by Access; other routes are not newly public.
- [ ] SSH is key-only and root login is disabled; a second session was tested.
- [ ] Restic repository is encrypted and its password exists off-server.
- [ ] `scripts/secret-scan.sh` passes on the working tree and the history.
