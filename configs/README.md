# configs/ — deployment templates

Everything here is a **template**, not a live file. `${UPPER_SNAKE_CASE}`
placeholders are rendered from `/sda/appdata/homelab.env` by
`scripts/render-configs.sh`; `{$VAR}` in the Caddyfile is resolved by Caddy
itself from `/etc/caddy/env`.

No secret value is stored here. Podman secrets are created by
`scripts/create-secrets.sh`; system credential files are created on the host
with `0600`/`0640` permissions.

## Layout

| Path | Purpose | Rendered to |
|---|---|---|
| `env.example` | non-secret variable inventory | `/sda/appdata/homelab.env` (manual) |
| `quadlet/` | `.network` / `.container` / `.disabled` units | per-owner Quadlet directories |
| `valkey/` | container entrypoint + healthcheck scripts | `/sda/appdata/<cache>/` |
| `caddy/` | Caddyfile + env template | `/etc/caddy/` |
| `prometheus/` | scrape config + rule files | `/sda/appdata/prometheus/config/` |
| `alertmanager/` | routing/receiver config | `/sda/appdata/alertmanager/` |
| `blackbox/` | blackbox module config | `/etc/blackbox_exporter/` |
| `grafana/` | provisioning + dashboard JSON | `/sda/appdata/grafana/provisioning/` |
| `systemd/` | native host units | `/etc/systemd/system/` |
| `network/` | NetworkManager/resolved split-DNS files | `/etc/...` |
| `restic/` | exclude list + manifest example | `/etc/restic/`, `/sda/appdata/` |

Specific mappings that are not one-to-one:

| Source | Destination |
|---|---|
| `quadlet/podman/postgres-provision.sql` | `/sda/appdata/postgres/provision.sql` |
| `valkey/valkey-start.sh` | `/sda/appdata/<app>-cache/valkey-start.sh` (mode `0755`) |
| `valkey/valkey-healthcheck.sh` | `/sda/appdata/<app>-cache/valkey-healthcheck.sh` (mode `0755`) |
| `blackbox/blackbox.yml` | `/etc/blackbox_exporter/blackbox.yml` |
| `restic/excludes.txt` | `/etc/restic/excludes.txt` |
| `restic/secrets-manifest.example` | `/sda/appdata/homelab-secrets-manifest.txt` (mode `0600`) |
| `caddy/caddy.env.example` | `/etc/caddy/env` (mode `0640`) |
| `cloudflared/cloudflared.env.example` | `/etc/cloudflared/cloudflared.env` (mode `0640`) |

## Render and install

```bash
sudo scripts/render-configs.sh \
  --env /sda/appdata/homelab.env \
  --out /sda/appdata/render \
  --strict
```

Review `/sda/appdata/render`, then install with `configs/ansible` (preferred) or
the copy commands in `docs/deployment.md`. After Quadlet changes:

```bash
sudo -u podman systemctl --user daemon-reload
sudo -u vaultwarden systemctl --user daemon-reload
sudo systemctl daemon-reload
```

## Disabled templates

- `quadlet/podman/ntfy.container`, `tika.container`, `gotenberg.container` have
  no `[Install]` section: they do not start at boot and are not dependencies of
  any other unit.

BentoPDF is now enabled as `quadlet/podman/bentopdf.container` (C3). Confirm the
Docker Hub namespace at pull time (`verification.md` U1) and pin the digest.

## Ownership of installed files

| Destination | Owner | Mode |
|---|---|---|
| `/home/<owner>/.config/containers/systemd/*` | the rootless owner | `0644` |
| `/etc/containers/systemd/*` | root | `0644` |
| `/etc/caddy/Caddyfile` | root:`${CADDY_GID}` | `0640` |
| `/etc/caddy/env` | root:`${CADDY_GID}` | `0640` |
| `/etc/cloudflared/cloudflared.env` | root:`${CLOUDFLARED_GID}` | `0640` |
| `/etc/systemd/system/*.service` | root | `0644` |
| `/sda/appdata/prometheus/config/*` | `podman` | `0640` |
| `/sda/appdata/alertmanager/alertmanager.yml` | `podman` | `0640` |
| valkey scripts | `podman` | `0755` |
