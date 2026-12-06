# Ansible project

Runs natively as `admin` on the host with `become: true`. It deploys only
non-secret rendered configuration and never creates secrets.

## Order

1. Fill `host_vars/homelab.yml` from `docs/variables.md` (the playbook fails on
   `REPLACE_ME`).
2. Render templates: `sudo scripts/render-configs.sh --env /sda/appdata/homelab.env --out /sda/appdata/render --strict`.
3. `ansible-playbook -i inventory/hosts.yml playbooks/verify.yml --check`
4. `ansible-playbook -i inventory/hosts.yml playbooks/site.yml --check --diff`
5. Review the diff, then (with phase approval) run without `--check`.

## Boundaries

- `common` changes SSH/sysctl/journald/logind — keep a second SSH session open.
- `accounts` creates users/directories; it never re-owns existing data.
- `podman` writes `storage.conf`; review the rootful graphroot separately
  (approval gate G2).
- `quadlet` installs rendered units and reloads the generators; it does not
  start services automatically.
- `native` installs Caddy/cloudflared/exporters/Restic units.

Secrets are created with `scripts/create-secrets.sh`; `/etc/caddy/env` and
`/etc/cloudflared/cloudflared.env` are created on the host with restricted
permissions and are not in this repository.
