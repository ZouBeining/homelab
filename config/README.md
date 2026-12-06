# config/ — host files referenced by docs/INSTALL.md

This directory exists so that the copy instructions in `docs/INSTALL.md` resolve
exactly as written (`../config/etc/...`). These files are part of the **host
installation baseline**, not the deployment templates.

Deployment templates (Quadlet, Caddy, Prometheus, ...) live in `configs/`.
The split is explained in `docs/conflicts.md` C5.

| File | Installed to | Purpose |
|---|---|---|
| `etc/ssh/sshd_config.d/10-hardening.conf` | `/etc/ssh/sshd_config.d/10-hardening.conf` | key-only SSH, no root login |
| `etc/sysctl.d/90-homelab.conf` | `/etc/sysctl.d/90-homelab.conf` | kernel hardening and inotify limits |
| `etc/systemd/journald.conf.d/10-homelab.conf` | `/etc/systemd/journald.conf.d/10-homelab.conf` | bounded persistent journal |
| `etc/systemd/logind.conf.d/10-homelab.conf` | `/etc/systemd/logind.conf.d/10-homelab.conf` | server keeps running with the lid closed |

Apply and verify each one with the commands in `docs/INSTALL.md`; do not copy
them blindly after the host has diverged from the baseline.
