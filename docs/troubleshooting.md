# Troubleshooting

> **Order for every incident:** stabilize → observe (read-only) → find the
> narrowest cause → fix → verify → record → rollback if the fix fails.
> **Never** start by "reinstalling", deleting data, running `chmod -R 777`,
> disabling TLS verification, opening a firewall port, or re-running a failed
> migration. Two failed fix attempts is a stop condition.

---

## 0. First five minutes

```bash
date; uptime; free -h; df -hT
systemctl --failed
sudo -u podman systemctl --user --failed
sudo -u vaultwarden systemctl --user --failed
journalctl -b -p err --no-pager | tail -50
sudo ss -lntup
sudo firewall-cmd --state; sudo firewall-cmd --get-active-zones
mountpoint /sda; findmnt /sda
```

Record the observed state before changing anything. Check whether the problem is
one service, one account, the host, the network, or DNS.

| Symptom class | Start at |
|---|---|
| container will not start | §2, §3 |
| generated unit missing | §3 |
| permission/mapping | §4, §5, §6 |
| database/cache | §7, §8 |
| name resolution | §9, §10, §15 |
| HTTPS/proxy/certificate | §11, §12 |
| Tunnel/Access | §13, §14 |
| email/Telegram | §16, §17 |
| metrics/alerts | §18, §19 |
| disk/SMART | §20, §21 |
| backup | §22, §23 |
| post-upgrade | §24 |

---

## 1. General read-only toolbox

```bash
# Units
systemctl status <unit> --no-pager
sudo -u podman systemctl --user cat <unit>.service
systemctl show <unit> -p Wants,Requires,After,Restart,MemoryMax,PidsLimit,CPUQuota
systemd-analyze verify <unit-file>
# Rootless
sudo -u podman podman info
sudo -u podman podman ps -a
sudo -u podman podman inspect <name> --format '{{json .State}}'
sudo -u podman journalctl --user-unit <name> -n 200 --no-pager
# Secrets (names only)
sudo -u podman podman secret ls
sudo -u podman podman inspect <name> --format '{{json .Config.Secrets}}'
# Network
sudo ss -lntup; sudo nft list ruleset | head -100
ip -br addr; ip route
# Mounts
findmnt -R /sda; stat -c '%U:%G %a %n' /sda/appdata/<svc>
```

Safe actions: `systemctl restart` of one unit, `daemon-reload`, re-reading logs.
Not safe without approval: deleting containers/volumes, `podman system prune`,
editing fstab, changing firewall zones, touching data.

---

## 2. Podman container startup failure

**Symptoms:** unit failed, `Error: ...`, container exits immediately.

**Causes:** wrong image/tag, missing secret, missing mount, wrong internal UID,
port already allocated, command/entrypoint error, database not ready, memory
limit too low.

**Read-only diagnosis:**

```bash
sudo -u podman systemctl --user status <unit> --no-pager
sudo -u podman podman ps -a --format '{{.Names}} {{.Status}} {{.Ports}}'
sudo -u podman podman logs --tail 200 <name>
sudo -u podman podman inspect <name> --format '{{.State.ExitCode}} {{.State.Error}}'
sudo -u podman podman inspect <image> --format '{{json .Config}}' | head -40
sudo ss -lntp | grep <port>
```

**Network:** confirm the unit's network exists in the same account's namespace
(`podman network ls` as that user). **Permissions:** check mount owner/mode and
secret presence. **Data integrity:** only if the failure follows a storage error;
stop the unit before any check.

**Fix pattern:** correct the tag, create the missing secret, fix the mount, or
raise a too-low limit — one change at a time. **Verify:** container
`active (running)` + health + app endpoint. **Rollback:** previous unit file and
tag; restart. If data was migrated, restore the pre-change backup (§23).

---

## 3. Quadlet generation failure

**Symptoms:** `systemctl --user start app` → "Unit app.service not found";
generated unit stale; warnings at `daemon-reload`.

**Causes:** wrong directory, wrong suffix, typo in a key, unit generator not
seeing the file, `[Install]` missing, editing without reload.

**Read-only diagnosis:**

```bash
ls -la ~podman/.config/containers/systemd/
/usr/lib/systemd/system-generators/podman-system-generator --version
systemctl --user daemon-reload        # prints generator errors
systemctl --user list-unit-files | grep <name>
systemctl --user cat <name>.service
journalctl --user -b | grep -i quadlet
```

For rootful: `/etc/containers/systemd/`, `systemctl daemon-reload`,
`journalctl -b | grep -i quadlet`.

**Fix:** move the file to the correct directory for the account, correct the key,
add `[Install] WantedBy=`, reload. **Note:** `systemctl enable` on a generated
unit does nothing; autostart comes from `[Install]`.

**Verify:** unit appears in `list-unit-files` as `generated`, starts, and its
`ExecStart` points at the intended image.

**Rollback:** remove the file, reload; the generated unit disappears.

---

## 4. systemd dependency errors

**Symptoms:** "Job for X failed because a required dependency failed",
ordering cycles, unit stopped when another stopped.

**Causes:** misuse of `Requires=`/`After=`, a missing `.network`/mount unit,
`RequiresMountsFor` on an absent path, or a `Wants=` unit that failed (should not
block).

**Read-only diagnosis:**

```bash
systemctl list-dependencies <unit>
systemctl show <unit> -p Wants,Requires,After,Before,RequiresMountsFor
systemctl status <failed-dependency> --no-pager
journalctl -u <unit> -b --no-pager | grep -iE 'dependency|order|mount'
mountpoint /sda; findmnt /sda
```

**Fix:** make the dependency match the real requirement (`Requires` only when
the service cannot function without it; `After` for ordering), fix the path or
mount, reload. Do not "solve" a cycle by deleting all dependencies.

**Verify:** `systemctl list-dependencies` shows the intended graph; the unit
starts with its dependencies healthy. **Rollback:** previous unit file.

---

## 5. Rootless user-mapping errors

**Symptoms:** `newuidmap: ... Operation not permitted`, `cannot set up
uid/gid mapping`, files owned by `nobody`/unexpected UID inside the container,
permission denied on appdata.

**Causes:** missing/overlapping subuid-subgid, `newuidmap` not setuid, changes not
re-logged after `/etc/subuid` edit, wrong `chown` of the bind mount.

**Read-only diagnosis:**

```bash
grep -E '^(podman|vaultwarden):' /etc/subuid /etc/subgid
ls -l /usr/bin/newuidmap /usr/bin/newgidmap
sudo -u podman podman unshare cat /proc/self/uid_map
sudo -u podman podman unshare cat /proc/self/gid_map
stat -c '%u:%g %a %n' /sda/appdata/<svc>
```

**Fix:** add non-overlapping ranges with `usermod --add-subuids/--add-subgids`;
restart the user manager (`loginctl terminate-user <user>` is disruptive — use it
only after approval) or reboot; then map the internal UID with
`podman unshare chown`.

**Verify:** `podman unshare id` shows the expected mapped root; container can read
its data. **Rollback:** do not remove ranges while containers exist; fix forward.

---

## 6. Bind-mount permission errors

**Symptoms:** container starts then cannot write/read its data; "Permission
denied" in logs; `.nfs`-style issues are not applicable.

**Causes:** host owner/mode does not match the **mapped** container UID;
directory created by root; SELinux labeling (only if SELinux is enforcing — it is
not the Arch default); read-only mount where write is needed.

**Read-only diagnosis:**

```bash
stat -c '%U:%G %u:%g %a %n' /sda/appdata/<svc> /sda/data/<svc>
findmnt -T /sda/appdata/<svc> -o TARGET,SOURCE,OPTIONS
sudo -u podman podman inspect <name> --format '{{json .Mounts}}'
sudo -u podman podman unshare stat -c '%u:%g %a %n' /sda/appdata/<svc>
getenforce 2>/dev/null || echo "no SELinux"
```

**Fix:** create/fix the directory as the owning account with the correct mapped
UID, or adjust the container `User=`/`Group=`. Never `chmod -R 777`.

**Verify:** write a test file as the container UID inside the container and as the
host account; confirm both. **Rollback:** none needed if ownership was correct;
restore the previous ownership if a mapping was changed.

---

## 7. Secret not readable

**Symptoms:** app starts but DB auth/SMTP fails; "No such file" for
`/run/secrets/...`; empty password.

**Causes:** secret created in another user's store, wrong secret name, unit not
declaring `Secret=`, app does not support the `_FILE` variable, file mode makes
it unreadable to the container process.

**Read-only diagnosis:**

```bash
sudo -u podman podman secret ls
sudo -u vaultwarden podman secret ls
sudo -u podman podman inspect <name> --format '{{json .Config.Secrets}}'
sudo -u podman podman exec <name> ls -l /run/secrets/ 2>/dev/null
sudo -u podman podman exec <name> sh -c 'test -r /run/secrets/<s> && echo readable'
```

Never print the value.

**Fix:** create the secret in the correct user's store; add the `Secret=` entry;
use a documented `_FILE` variable or mount the file at a supported path.

**Verify:** app health + a real login/SMTP test. **Rollback:** restart with the
previous unit; secrets are not deleted unless the app is being decommissioned.

---

## 8. PostgreSQL cannot connect

**Symptoms:** app logs `connection refused`/`password authentication failed`;
`pg_isready` fails; `pg_up=0`.

**Causes:** postgres unit not started, wrong host/port/db/user, secret mismatch,
role missing, `pg_hba`/SCRAM, network not attached, disk full, corrupted cluster.

**Read-only diagnosis:**

```bash
sudo -u podman systemctl --user status postgres --no-pager
sudo -u podman podman exec postgres pg_isready -U postgres
sudo -u podman podman logs --tail 200 postgres
sudo -u podman podman exec postgres psql -U postgres -c '\l'
sudo -u podman podman exec postgres psql -U postgres -c '\du'
sudo -u podman podman exec postgres psql -U postgres -c 'show max_connections;'
df -hT /sda
```

**Fix:** start dependencies; recreate a missing role/db from provisioning; reset a
role password if the secret is confirmed wrong (approval; update the consumer
secret too). If the cluster is corrupted, stop and restore (§23), do not
`initdb` over it.

**Verify:** `pg_isready`, app login, a simple query as the app role.
**Rollback:** revert the role/db change; restore from dump if necessary.

---

## 9. Valkey authentication failure

**Symptoms:** app logs `NOAUTH`, `WRONGPASS`, `Connection refused`; cache errors in
Nextcloud/Paperless admin.

**Causes:** wrong secret, container started with a stale runtime config, missing
`requirepass`, wrong host/port, cache not started.

**Read-only diagnosis:**

```bash
sudo -u podman systemctl --user status <cache> --no-pager
sudo -u podman podman logs --tail 100 <cache>
sudo -u podman podman exec <cache> sh -c 'valkey-cli ping'
sudo -u podman podman exec <cache> sh -c 'valkey-cli --no-auth-warning -a "$(cat /run/secrets/<s>)" ping'
```

**Fix:** recreate the secret consistently (both cache and app), restart the cache
then the app. Never disable authentication to "test".

**Verify:** `PONG` with auth, app cache status OK, sessions work.
**Rollback:** cache data is regenerable; revert the secret and restart.

---

## 10. DNS resolution failure

**Symptoms:** apps/hosts cannot resolve names; `dig` timeouts; clients lose
internal names.

**Causes:** Technitium down, wrong router DHCP DNS, firewall blocking 53,
forwarder failure, host split-DNS misconfiguration, network change.

**Read-only diagnosis:**

```bash
sudo systemctl status technitium --no-pager
sudo podman logs --tail 200 technitium
dig +short @${LAN_SERVER_IP} <name>
dig +short @1.1.1.1 <name>
resolvectl status; resolvectl query <name>
sudo ss -lntup | grep ':53'
sudo firewall-cmd --get-active-zones
```

**Fix:** start Technitium; correct the router DNS option; fix the firewall;
correct `resolvectl` routing domains; verify forwarders. Do not change the host's
default DNS to Technitium as a workaround.

**Verify:** LAN and tailnet resolution, external resolution, and the DNS probe
alert clears. **Rollback:** revert the specific DNS config file and re-run the
dispatcher.

---

## 11. Split-horizon anomaly

**Symptoms:** LAN and Tailscale clients get the wrong address (or the public one);
one path works, the other does not.

**Causes:** only one view configured; Technitium cannot distinguish client groups;
cached negative answers; a public record shadowing the internal view.

**Read-only diagnosis:**

```bash
dig +short @${LAN_SERVER_IP} <name>
dig +short @${TAILSCALE_SERVER_IP} <name>
dig +short <name> @1.1.1.1
# From a tailnet client: nslookup <name> (and check the resolver used)
```

**Fix:** correct the split-horizon view/zone, ensure the LAN and tailnet source
addresses map to the intended groups, flush client caches. **Verify:** both
clients get their own address and open the app. **Rollback:** restore the
previous zone/view export.

---

## 12. Caddy reverse-proxy errors

**Symptoms:** 502/504, wrong app, redirect loop, headers missing.

**Causes:** wrong upstream port, app down, Caddyfile typo, app trust in proxy
wrong, body-size limit, real-IP header handling.

**Read-only diagnosis:**

```bash
sudo systemctl status caddy --no-pager
sudo journalctl -u caddy -n 200 --no-pager
sudo /usr/local/bin/caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
curl -sv --resolve <host>:443:127.0.0.1 https://<host>/ 2>&1 | head -60
sudo -u podman podman ps --format '{{.Names}} {{.Ports}}'
```

**Fix:** correct the upstream/typo, start the app, adjust the app's trusted proxy
to the observed Caddy source, raise a legitimate body limit. Do not disable HTTPS
or trust all proxies.

**Verify:** 200/expected redirect, app login, headers (`X-Forwarded-For`,
`X-Forwarded-Proto`). **Rollback:** previous Caddyfile + reload.

---

## 13. TLS certificate errors

**Symptoms:** browser warning, `NET::ERR_CERT_*`, ACME failures, expiring cert.

**Causes:** DNS-01 token permissions wrong, DNS propagation, CAA, clock skew,
Caddy data dir permissions, hostname mismatch, client using old DNS.

**Read-only diagnosis:**

```bash
sudo journalctl -u caddy -n 300 --no-pager | grep -iE 'acme|certificate|dns'
openssl s_client -connect 127.0.0.1:443 -servername <host> </dev/null 2>/dev/null | openssl x509 -noout -subject -issuer -dates
curl -vI https://<host> 2>&1 | grep -E 'subject|issuer|expire'
date -u; timedatectl
sudo ls -l /var/lib/caddy/.local/share/caddy/certificates/
```

**Fix:** correct the API token (Zone.Zone:Read + Zone.DNS:Edit), wait for DNS,
fix clock, fix state permissions, then restart Caddy. Never set
`insecure_skip_verify`.

**Verify:** chain validates; expiry > 14 days; blackbox TLS probe passes.
**Rollback:** restore the previous token/config; old certs remain in state until
renewed.

---

## 14. Cloudflare Tunnel disconnected

**Symptoms:** public hostname 1033/502/530, Dashboard shows unhealthy, cloudflared
logs reconnect.

**Causes:** invalid/rotated token, outbound blocked, DNS/Internet outage,
cloudflared crash, tunnel deleted, wrong route.

**Read-only diagnosis:**

```bash
sudo systemctl status cloudflared --no-pager
sudo journalctl -u cloudflared -n 200 --no-pager
sudo ss -lntup | grep cloudflared        # must be empty
curl -sS -o /dev/null -w '%{http_code}\n' https://<public-host>/
sudo systemctl status caddy --no-pager
```

**Fix:** update the token from the Dashboard, restart; verify outbound; correct
the route to Caddy. Do not add a router port-forward.

**Verify:** tunnel healthy, public host serves via Caddy, LAN unaffected.
**Rollback:** previous token/route.

---

## 15. Cloudflare Access anomaly

**Symptoms:** public BentoPDF loops on login, 403 for an authorized user, or
(unexpected) direct access without login.

**Causes:** Access app not covering the hostname, policy not Allow, IdP session,
cookie/domain mismatch, or the request bypasses Cloudflare (LAN/Tailscale).

**Read-only diagnosis:**

```bash
curl -sSI https://bentopdf.${DOMAIN} | head -20      # expect Access redirect
# Browser devtools: look for CF_Authorization cookie and Access redirect chain
# From LAN: curl -sSI --resolve bentopdf.${DOMAIN}:443:${LAN_SERVER_IP} https://bentopdf.${DOMAIN}
```

**Fix:** correct the Access application/policy; ensure the root cause is not a
Tunnel route bypass. **Verify:** unauthenticated request blocked, authenticated
request works, LAN/Tailscale direct still works. **Rollback:** previous policy.

**Crucial check:** an unauthenticated 200 from the Internet is a security
incident, not a UX bug.

---

## 16. Tailscale DNS anomaly

**Symptoms:** tailnet clients cannot resolve internal names or reach the app while
LAN works.

**Causes:** split DNS not configured, ACL blocking 53, Technitium answering the LAN
address to tailnet clients, Tailscale offline.

**Read-only diagnosis:**

```bash
tailscale status
tailscale ip -4
tailscale netcheck
# Console: DNS split nameserver, ACL/Grants
dig +short @${TAILSCALE_SERVER_IP} <name>
```

**Fix:** correct split DNS/ACL; ensure split-horizon answers the Tailscale IP;
restart the client. **Verify:** `nslookup` on the tailnet and app load.
**Rollback:** previous DNS/ACL configuration.

---

## 17. SMTP send failure

**Symptoms:** app test email fails; Alertmanager cannot send; 535/connection
timeout.

**Causes:** wrong SMTP host/port/security, token permission, unverified
destination on the free plan, token reused/replaced, DNS/RPKI issue, email
sending Beta outage.

**Read-only diagnosis:**

```bash
# Do not print the token. Test connectivity only:
timeout 10 openssl s_client -connect smtp.mx.cloudflare.net:465 -quiet </dev/null
sudo -u podman podman logs --tail 100 <app> | grep -iE 'smtp|mail|535|tls'
# Alertmanager:
sudo journalctl -u alertmanager -n 100 --no-pager | grep -i smtp
```

**Fix:** correct the port/security (465 implicit TLS only), re-mint an Email
Sending: Edit token, verify the destination address on the free plan, update the
Podman secret and restart. Fall back to the documented Outlook legacy config only
as a tested, recorded change.

**Verify:** a real test email from every sender. **Rollback:** previous secret /
config.

---

## 18. Telegram notification failure

**Symptoms:** no Telegram message while email works; 401/400 from Bot API.

**Causes:** wrong token/chat ID, bot removed from the chat, network egress, wrong
`parse_mode` (MarkdownV2 escaping), chat ID file has whitespace.

**Read-only diagnosis:**

```bash
# Names only; never print the token.
sudo -u podman podman logs --tail 100 alertmanager | grep -i telegram
sudo -u podman podman inspect alertmanager --format '{{json .Config.Secrets}}'
# Validate chat id file content type (integer) without echoing secrets:
sudo -u podman podman exec alertmanager sh -c 'grep -Eq "^[0-9]+$" /run/secrets/telegram-chat && echo numeric'
```

**Fix:** correct the chat ID/token via a new secret, restart Alertmanager. Use
`parse_mode: HTML` or escape MarkdownV2. **Verify:** test alert arrives.
**Rollback:** previous secret/config.

---

## 19. Prometheus scrape failure

**Symptoms:** target DOWN, no data, rule errors.

**Causes:** exporter down, wrong target/port, firewall, config typo, rule syntax,
network namespace mismatch, retention/disk full.

**Read-only diagnosis:**

```bash
curl -s http://${LAN_SERVER_IP}:<exporter-port>/metrics | head
sudo systemctl status <exporter> --no-pager
curl -s http://127.0.0.1:19090/api/v1/targets | jq '.data.activeTargets[] | {scrapeUrl,health,lastError}'
promtool check config /sda/appdata/prometheus/config/prometheus.yml
promtool check rules /sda/appdata/prometheus/config/rules/*.yml
sudo journalctl -u prometheus -n 200 --no-pager
```

**Fix:** start/correct the exporter, fix the scrape config, validate and reload.
Do not reduce scrape intervals as a first response.

**Verify:** target UP, samples flowing, alerts evaluate without error.
**Rollback:** previous config + reload.

---

## 20. Alertmanager notification failure

**Symptoms:** alerts fire in Prometheus but no delivery; `amtool` shows issues.

**Causes:** bad config, wrong receiver route, SMTP/Telegram failure, inhibition
too broad, alert labels not matching.

**Read-only diagnosis:**

```bash
amtool check-config /sda/appdata/alertmanager/alertmanager.yml
amtool alert query --alertmanager.url=http://127.0.0.1:19093
amtool config routes test --config.file=/sda/appdata/alertmanager/alertmanager.yml severity=critical
sudo journalctl -u alertmanager -n 200 --no-pager
```

**Fix:** correct the route/receiver/inhibition; validate; restart; test with
`amtool alert add`. **Verify:** delivery to both channels, resolution once.
**Rollback:** previous config.

---

## 21. SMART alert

**Symptoms:** `SmartStatusFailure`, reallocated sectors, pending sectors,
temperature warnings.

**Read-only diagnosis:**

```bash
sudo smartctl -a /dev/sda
sudo smartctl -a /dev/sdb
sudo smartctl -x /dev/sda | head -80
curl -s http://${LAN_SERVER_IP}:9633/metrics | grep smartctl_device_smart_status
```

**Response:** a failing SMART status is a hardware warning, not a service bug.

1. Confirm the device identity (serial, model) and that it is the expected disk.
2. Take an immediate backup if possible (the disk may be dying).
3. Do not run a long self-test on a disk with pending sectors without a backup.
4. Plan replacement; never re-initialize a failing disk in place.
5. Record the alert and decision.

Do not silence the alert permanently.

---

## 22. Disk space full

**Symptoms:** writes fail, PostgreSQL logs "No space left", apps return 500.

**Read-only diagnosis:**

```bash
df -hT; df -i
sudo btrfs filesystem usage /
sudo du -xhd1 /sda 2>/dev/null | sort -h
sudo -u podman podman system df
sudo journalctl --disk-usage
sudo restic snapshots
```

**Fix (safe, in order):** vacuum journald per policy; prune unused images
(dangling only); remove approved temporary/old logs; prune Restic per retention
(with approval); move large media to a new disk (planned migration). **Never**
delete appdata, PostgreSQL directories or snapshots to free space without
approval.

**Verify:** free space above thresholds, services healthy, alerts clear.
**Rollback:** none for deletions; restore from backup if something was removed
by mistake.

---

## 23. Restic backup failure

**Symptoms:** non-zero exit, "repository is already locked", disk not found,
permission denied.

**Causes:** cold disk absent/wrong UUID, mount point wrong, repository lock from a
crashed run, password file missing, disk full, staging dump failure.

**Read-only diagnosis:**

```bash
systemctl status restic-backup.service --no-pager
journalctl -u restic-backup.service -n 200 --no-pager
findmnt ${COLD_BACKUP_MOUNTPOINT}; lsblk -o NAME,UUID,FSTYPE,MOUNTPOINTS
sudo restic -r "$RESTIC_REPOSITORY" --password-file /etc/restic/repository-key snapshots
sudo restic -r "$RESTIC_REPOSITORY" --password-file /etc/restic/repository-key unlock   # only after confirming no run is active
```

**Fix:** attach/mount the correct disk (UUID verified), fix permissions, remove a
stale lock only after confirming no other run, free space, fix the dump. **Never**
point the job at a different path to "make it work".

**Verify:** guard passes, backup completes, `check` passes, metrics fresh.
**Rollback:** none; re-run the job.

---

## 24. Restic restore failure

**Symptoms:** "wrong password", snapshot not found, checksum errors, restore path
unexpected.

**Causes:** wrong repository/password, wrong snapshot ID, corrupted repository,
target path existing with conflicting data, insufficient space.

**Read-only diagnosis:**

```bash
sudo restic -r "$RESTIC_REPOSITORY" --password-file /etc/restic/repository-key snapshots
sudo restic -r "$RESTIC_REPOSITORY" --password-file /etc/restic/repository-key check --read-data-subset=1/7
sudo restic -r "$RESTIC_REPOSITORY" --password-file /etc/restic/repository-key ls latest | head
df -hT ${COLD_BACKUP_MOUNTPOINT} /sda
```

**Fix:** use the correct password/repo; restore to an empty safe path; if checksums
fail, try an older snapshot and read the repository's failure guidance. If the
password is lost, **stop**: the repository is unrecoverable.

**Verify:** restored files match count/checksum; app starts from the restored
copy in a safe path before swapping.

---

## 25. Service upgrade data incompatibility

**Symptoms:** new version starts then fails migrations; app errors on schema;
data unreadable; "downgrade is not supported".

**This is the highest-risk failure.** Response:

1. Stop the service **immediately**; stop writing to the data.
2. Read the new version's release/migration notes for downgrade guidance.
3. Determine whether the migration committed. If it did, rollback = restore the
   pre-upgrade dump/snapshot, not merely re-tagging.
4. Restore into a safe path/scratch DB, verify, then production restore with
   approval.
5. Record the incident; pin the previous digest and add a note to
   `verification.md`.

**Prevention:** read migration notes, back up, test on a copy, never combine a
major DB upgrade with an app upgrade.

---

## 26. Incident record template

```text
Time detected / resolved:
Impact (services, users, data):
Observed symptoms:
Read-only evidence:
Root cause:
Fix applied (approval reference):
Verification:
Rollback needed? (yes/no, reference):
Follow-up / prevention:
```

## 27. Forbidden "fixes"

- `chmod -R 777` / `chown -R` over `/sda` or `/`;
- disabling TLS verification, `admin off` while debugging production, or opening
  0.0.0.0 ports;
- deleting a container/volume/image that holds data or a rollback artifact;
- re-running a failed migration, `initdb` over an existing cluster, or `fsck -y`
  on a mounted filesystem;
- permanently silencing an alert instead of fixing the cause;
- storing a secret in a command line to "test quickly";
- adding a public Tunnel route to bypass a Caddy/Access problem;
- restoring over live production data without a tested copy.
