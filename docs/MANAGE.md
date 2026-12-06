# Management: Ansible, Cockpit, Monitoring and Backup

> **Entry point referenced by `docs/INSTALL.md`.** This file is the management
> hub; the authoritative detail lives in `monitoring.md`, `backup-restore.md`,
> `maintenance.md` and `troubleshooting.md`.
> **Nothing here authorizes a destructive action.** Ansible changes follow the
> approval matrix in `deployment.md` §1.

---

## 1. Ansible

### 1.1 Role in this project

Ansible runs **natively on the host as `admin`** and manages the same host in
the initial phase (inventory `homelab`), with the structure ready for additional
hosts later. It uses `become: true` for system changes. It is **not** installed
inside a container and does not run as `podman` or `vaultwarden`.

Responsibilities:

- install/verify host packages and service accounts;
- create/refresh non-secret configuration from `configs/` (rendered);
- place Quadlet files, Caddyfile, Prometheus/Alertmanager/Grafana config;
- enable and restart units in the correct order;
- run read-only verification and acceptance checks;
- **never** create or print secrets, and never write them to Git.

### 1.2 Project structure

```text
configs/ansible/
├── ansible.cfg
├── inventory/
│   └── hosts.yml                # homelab host, local connection or SSH
├── group_vars/
│   └── all.yml                 # non-secret defaults (ports, paths, timers)
├── host_vars/
│   └── homelab.yml             # observed values (no secrets)
├── playbooks/
│   ├── site.yml                # ordered entry point
│   ├── bootstrap.yml           # packages, accounts, directories
│   ├── containers.yml          # Quadlet deployment
│   ├── edge.yml                # Caddy, cloudflared, firewall, DNS
│   ├── monitoring.yml          # exporters, Prometheus, Alertmanager, Grafana
│   ├── backup.yml              # Restic units and timers
│   └── verify.yml              # read-only checks
├── roles/
│   ├── common/                 # base packages, sysctl, journald, logind
│   ├── accounts/               # users, subuid, linger, directories
│   ├── podman/                 # storage.conf, networks, secrets presence
│   ├── quadlet/                # render + install + daemon-reload
│   ├── caddy/                  # build/install, Caddyfile, unit
│   ├── prometheus/             # config + rules + unit
│   ├── alertmanager/           # config + secrets mount
│   ├── grafana/                # provisioning + datasource
│   └── restic/                 # guard script, units, timers
└── README.md
```

### 1.3 Inventory and variables

- Inventory may use `ansible_connection=local` for the single host; it is still
  a real inventory entry so a second node can be added without restructuring.
- Only non-secret values belong in `group_vars`/`host_vars`; real values come
  from `configs/env.example` rendered to the live env file.
- Secrets are created manually / by a reviewed script on the host and are never
  passed as Ansible variables from the repository. If Ansible Vault is used for
  any non-Podman credential, the vault password is supplied interactively and
  never committed.

### 1.4 Commands

```bash
cd configs/ansible
ansible-playbook -i inventory/hosts.yml playbooks/verify.yml --check
ansible-playbook -i inventory/hosts.yml playbooks/site.yml --check --diff
# Review the diff, then (with phase approval):
ansible-playbook -i inventory/hosts.yml playbooks/site.yml --diff
```

Rules:

- `--check` first; a plan that is not understood is not applied.
- `--diff` output is reviewed for secrets; a task that would print a secret is
  a bug.
- A playbook must be idempotent; a second run reports no changes for stable
  resources.
- `become` is used explicitly per task/play; no global password in a file.
- Do not run `site.yml` on a partially deployed phase; use the phase playbook.

---

## 2. Cockpit

Cockpit is a **host management UI**, not an application container.

```bash
sudo pacman -S --needed cockpit
sudo systemctl enable --now cockpit.socket
sudo systemctl status cockpit.socket --no-pager
```

Design:

- Listen on TCP 9090; access **only** from `${LAN_SUBNET}` and `tailscale0`
  (firewalld zones in `security.md` §5.2). Never publish through the Tunnel or
  through Caddy.
- Authenticate with a system administrator account; no shared `admin` password.
- If Cockpit's own TLS certificate is self-signed, the browser warning is
  documented; do not disable TLS verification in a proxy to "fix" it. A future
  option is a proper certificate trusted by clients, but it must be designed and
  approved separately.
- Cockpit must not be installed/started with the `cockpit-docker`/`cockpit-podman`
  extension unless the added capability is explicitly needed and reviewed.

Verification:

```bash
ss -lntp | grep 9090
sudo firewall-cmd --zone=homelab-lan --list-ports
# From LAN: https://${LAN_SERVER_IP}:9090  (login as admin)
# From outside: must be unreachable
```

---

## 3. Monitoring

Authoritative detail: [`monitoring.md`](monitoring.md).

Summary:

- Native exporters: node, blackbox, systemd, smartctl, podman (pending), plus
  postgres_exporter for database state. All listen on `127.0.0.1`.
- Prometheus, Grafana, Alertmanager and postgres_exporter run on
  `monitoring-network`; native exporters are firewalled to that subnet. See the
  C8 decision.
- Alert delivery: email (Cloudflare Email Sending) + Telegram. ntfy retained but
  disabled.
- Dashboards: provisioned; the bundled overview dashboard plus documented
  official dashboard IDs (pin the revision).
- Acceptance requires a real test alert delivered to both channels.

Quick checks:

```bash
curl -s http://127.0.0.1:19090/-/ready
curl -s http://127.0.0.1:19090/api/v1/targets | head
curl -s http://127.0.0.1:19093/-/ready
curl -s http://127.0.0.1:13000/api/health
sudo promtool check config /sda/appdata/prometheus/config/prometheus.yml
sudo amtool check-config /sda/appdata/alertmanager/alertmanager.yml
```

---

## 4. Restic

Authoritative detail: [`backup-restore.md`](backup-restore.md).

Summary:

- One encrypted repository on the cold 1 TB ext4 disk; the disk is not
  permanently mounted.
- Before anything: verify the **UUID** (not just the mount point), filesystem,
  mount point, free space; fail closed when unmounted.
- Logical PostgreSQL dumps are produced before the file-level backup; a raw copy
  of a running data directory is forbidden.
- Weekly backup; monthly restore drill; `restic check` after each backup.
- The repository password is hand-copied by the user and stored on the server
  only as `/etc/restic/repository-key` (`0600`) for the timer.

Quick checks:

```bash
sudo systemctl status restic-backup.timer --no-pager
systemctl list-timers 'restic-*'
sudo journalctl -u restic-backup.service -n 100 --no-pager
sudo restic -r "${RESTIC_REPOSITORY}" --password-file /etc/restic/repository-key snapshots
```

---

## 5. Day-2 routine

| Frequency | Task | Reference |
|---|---|---|
| daily (automatic) | metrics, alerts, backup timer | `monitoring.md` |
| weekly | review alerts, disk usage, backup status | `maintenance.md` §2 |
| weekly (when disk attached) | run backup, `restic check` | `backup-restore.md` |
| monthly | restore drill, snapshot review, SMART report | `backup-restore.md` §8 |
| monthly | patch review (security updates), Caddy rebuild if needed | `maintenance.md` §4 |
| quarterly | credential/secret review, Access policy review, firewall review | `security.md` |
| yearly | PostgreSQL major-version evaluation (not an automatic upgrade) | `maintenance.md` §6 |

Every change follows **检查 → 计划 → 批准 → 实施 → 验证 → 记录** and adds an
entry to `acceptance.md` or the relevant runbook.

---

## 6. Which document to open

| Question | Document |
|---|---|
| How do I deploy from zero? | `deployment.md` |
| What is the exact unit/config? | `configs/` + `CONTAINER.md` |
| Why is a hostname/port open? | `NETWORK.md` + `security.md` |
| How do I upgrade/roll back? | `maintenance.md` |
| Something is broken | `troubleshooting.md` |
| What counts as done? | `acceptance.md` |
