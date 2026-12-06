# Quadlet sources

These are templates. Install them to the owner's Quadlet directory **after**
rendering `${...}` values:

| Source | Owner | Live directory |
|---|---|---|
| `podman/*.container`, `podman/*.network` | `podman` | `/home/podman/.config/containers/systemd/` |
| `vaultwarden/*` | `vaultwarden` | `/home/vaultwarden/.config/containers/systemd/` |
| `rootful/*` | root | `/etc/containers/systemd/` |

Rules enforced in these files:

- `Description=<name> (<purpose>)`, never `(rootless)`/`(container)`.
- Applications publish only on `127.0.0.1`; databases/caches publish nothing.
- `RequiresMountsFor=` covers every `/sda` bind mount.
- `Requires=`/`After=` follow the semantics in `docs/architecture.md` §8.
- Every unit has `MemoryMax`, `PidsLimit`, journald logging and a restart policy.
- Secrets are mounted at explicit targets; no secret appears in `Environment=`.

After copying:

```bash
sudo -u podman systemctl --user daemon-reload
sudo -u vaultwarden systemctl --user daemon-reload
sudo systemctl daemon-reload
```

`systemctl enable` does not work on generated units; autostart comes from
`[Install] WantedBy=`. Units without `[Install]` (`ntfy`, `tika`, `gotenberg`,
`podman-exporter`) are intentionally inert until enabled after their decision
gate.
