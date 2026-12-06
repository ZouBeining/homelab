# Network, DNS, Caddy, Cloudflare and Tailscale

> **Status:** the topology is **Confirmed** by the baseline; concrete addresses,
> tokens and domains are placeholders. Every "verify" step is mandatory before a
> phase is accepted.
> **Entry point for `docs/INSTALL.md`:** this file is the `NETWORK.md` referenced
> there (see `conflicts.md` C5).

---

## 1. Topology

```text
                       Internet
                          │  (HTTPS 443)
                    Cloudflare edge
                    ├── DNS (zone ${DOMAIN})
                    ├── Tunnel (outbound-only, remote-managed)
                    └── Access (BentoPDF only)
                          │
              encrypted outbound connection
                          │
        ┌─────────────────▼──────────────────────────────┐
        │ HomeLab host                                    │
        │                                                │
        │  cloudflared ──https://127.0.0.1:443──▶ Caddy  │
        │                                     │          │
        │  LAN clients ───────────────────────┤          │
        │  Tailscale clients ─────────────────┤          │
        │                                     ▼          │
        │  Caddy → 127.0.0.1:18xxx → containers           │
        │                                                │
        │  Technitium :53 (LAN IP, Tailscale IP)         │
        │  host DNS: external via systemd-resolved       │
        └────────────────────────────────────────────────┘
```

Confirmed rules:

- Caddy is a **native** service, not a container.
- cloudflared is a **native** service, outbound only, and reaches **only** Caddy.
- The router keeps DHCP; Technitium is only a DNS server.
- One official domain per app on every path.
- No port-forwarding on the router for the Tunnel or for any service.
- The public matrix is enforced by Tunnel routes, Caddy site policy, firewalld
  and Cloudflare Access together.

---

## 2. Podman networks

| Network | Members | Purpose | Exposure |
|---|---|---|---|
| `backend-network` | shared `postgres`, `nextcloud`, `nextcloud-cache`, `paperless-ngx`, `paperless-cache` | application ↔ database/cache | no host port, no external route |
| `vaultwarden-network` | `vaultwarden`, `vaultwarden-postgres` | isolated Vaultwarden stack | no host port, no external route |
| `monitoring-network` | Prometheus, Grafana, Alertmanager, postgres_exporter | monitoring segment; fixed subnet `${MONITORING_SUBNET}` | only loopback-published UIs |
| `ingress-network` | **currently no members** | reserved for a future concrete need | none |

Design notes:

- **`backend-network` is not `Internal=true`.** An internal Podman network
  removes outbound connectivity, which would break Nextcloud and Paperless SMTP
  and package/update traffic. Isolation is enforced by: no published ports,
  membership limited to the named services, and no route from Caddy.
- **Vaultwarden is not on `backend-network`.** It has its own network, its own
  PostgreSQL and its own user namespace.
- The monitoring services use **`monitoring-network`** (decision C8,
  `conflicts.md`). Native exporters listen on `${LAN_SERVER_IP}` and firewalld
  opens their ports only to `${MONITORING_SUBNET}`; Prometheus scrapes them by
  IP. See §8.
- Creating a network with no member is not a goal; `ingress-network` stays empty
  until a service genuinely joins it.

### 2.1 Port publishing rules

- Every application port is published as `127.0.0.1:<high port>:<container port>`.
- Databases, caches and exporters publish **nothing**.
- Technitium is the only container allowed to bind a non-loopback host address
  (UDP/TCP 53 on `${LAN_SERVER_IP}` and `${TAILSCALE_SERVER_IP}`).
- No container uses `Network=host`.
- No `--publish 0.0.0.0:...` for an application.

### 2.2 Verification

```bash
ss -lntup
sudo -u podman podman network inspect backend-network
sudo -u podman podman ps --format '{{.Names}} {{.Ports}}'
sudo -u vaultwarden podman ps --format '{{.Names}} {{.Ports}}'
sudo podman ps --format '{{.Names}} {{.Ports}}'
```

Expected: Caddy on 0.0.0.0:80/443, SSH on 22, Cockpit on 9090, Technitium on 53,
applications on 127.0.0.1 high ports, native exporters on `${LAN_SERVER_IP}` only,
and Prometheus/Grafana/Alertmanager on `127.0.0.1` published ports. Anything else
is a finding.

---

## 3. Firewall

The firewall design is specified in `security.md` §5.2 (zones `homelab-lan`,
`homelab-tailscale`, default `drop`). Network-specific consequences:

- LAN clients reach only 22, 53, 80, 443 and 9090.
- Tailscale clients reach the same set through `tailscale0`.
- The `homelab-monitoring` zone allows `${MONITORING_SUBNET}` to reach exporter
  ports 9100/9115/9558/9633/9882 only.
- The public Internet reaches nothing directly; Cloudflare Tunnel is outbound.
- Loopback-only application ports are unreachable from other hosts by design.
- Rootful Podman may insert nftables rules for published ports; because
  Technitium publishes only 53, inspect `nft list ruleset` after starting it and
  confirm 15380 is **not** published.

---

## 4. DNS: Technitium, split horizon, host resolution

### 4.1 Roles

| Name | Zone/records | Consumers |
|---|---|---|
| `${DOMAIN}` (public) | Cloudflare DNS: proxied record only for BentoPDF (and Nextcloud if C1 is enabled); no public record for internal-only apps | Internet |
| `${DOMAIN}` (internal view) | Technitium answer overrides: app hostname → `${LAN_SERVER_IP}` or `${TAILSCALE_SERVER_IP}` depending on client group | LAN and tailnet clients |
| `home.arpa` | internal infrastructure names (e.g. `dns.home.arpa`, `caddy.home.arpa`) | LAN and tailnet |
| host resolver | external DNS (`1.1.1.1`, `1.0.0.1`) for everything except the internal domains | the host |

Technitium does **not** take over DHCP. The router continues to hand out
addresses and pushes `${LAN_SERVER_IP}` as the DNS server (router configuration
is the user's responsibility; record the current setting in `variables.md`).

### 4.2 Internal records

Recommended internal names (all are **Advice**; the user may choose a scheme,
but it must be recorded):

| Record | Type | Value |
|---|---|---|
| `dns.home.arpa` | A | `${LAN_SERVER_IP}` |
| `caddy.home.arpa` | A | `${LAN_SERVER_IP}` |
| `nextcloud.${DOMAIN}` | A (internal view) | LAN IP for LAN clients, Tailscale IP for tailnet clients |
| `vaultwarden.${DOMAIN}` | A (internal view) | same |
| `bentopdf.${DOMAIN}` | A (internal view) | same |
| `jellyfin.${DOMAIN}` | A (internal view) | same |
| `paperless.${DOMAIN}` | A (internal view) | same |
| `grafana.${DOMAIN}` | A (internal view) | same |
| `technitium.${DOMAIN}` | A (internal view) | same |

Implementation options (choose one, record which):

1. **Technitium "Split Horizon" app** — maintains separate versions of a zone
   per client group and is the intended mechanism for "same name, different
   answer". Its availability and version compatibility are **To be checked from
   docs** for the pinned image.
2. **Per-host internal zones** — create an authoritative zone for each fully
   qualified name (e.g. `nextcloud.${DOMAIN}`) with an apex A record. Valid DNS,
   but more zones to maintain; use only if option 1 is unavailable.

Never create a full internal copy of the public `${DOMAIN}` zone unless every
public record is replicated; a partial copy silently breaks names.

### 4.3 DNS forwarding loop prevention

- Technitium forwarders point **outward** to public resolvers (or DoH), never to
  the host's own resolver, and never to a resolver that forwards back to
  Technitium.
- The host's default resolver is external; only the internal domains are routed
  to Technitium.
- Technitium recursion must not be reachable from the Internet (firewall), so it
  cannot be used as an open resolver.
- If the router's upstream DNS is Technitium, that is a loop; record the router
  setting and break the cycle.

Verification:

```bash
# From a LAN client:
dig +short nextcloud.${DOMAIN} @${LAN_SERVER_IP}
dig +short example.org @${LAN_SERVER_IP}
# From the host:
resolvectl query nextcloud.${DOMAIN}
resolvectl query example.org
# Loop check: Technitium must not query itself.
sudo podman logs technitium | grep -iE 'forward|loop|timeout'
```

### 4.4 Host split DNS with NetworkManager + systemd-resolved

The host must keep using external DNS for general names and send only the
internal domains to Technitium.

`/etc/systemd/resolved.conf.d/90-homelab.conf` (shipped as a template):

```ini
[Resolve]
DNS=1.1.1.1#cloudflare-dns.com 1.0.0.1#cloudflare-dns.com
FallbackDNS=9.9.9.9#dns.quad9.net
Domains=~.
DNSOverTLS=yes
DNSSEC=allow-downgrade
Cache=yes
```

`Domains=~.` makes the global scope the default route; the per-link routing
domains below are more specific and take precedence.

NetworkManager must use resolved:

```ini
# /etc/NetworkManager/conf.d/90-dns.conf
[main]
dns=systemd-resolved
```

Routing domains and the internal server are applied per link by a dispatcher
script (`configs/network/90-homelab-dns`), because NetworkManager's DHCP-provided
DNS must not become the resolver for internal names:

```sh
#!/bin/sh
# /etc/NetworkManager/dispatcher.d/90-homelab-dns
IFACE="$1"; ACTION="$2"
[ "$ACTION" = "up" ] || exit 0
resolvectl dns "$IFACE" "${LAN_SERVER_IP}"
resolvectl domain "$IFACE" "~${DOMAIN}" "~home.arpa"
```

The dispatcher runs as root, must be `0755 root:root`, and must never echo a
secret. Its variables are rendered from `configs/env.example` at deploy time.
Verify:

```bash
resolvectl status
resolvectl domain
dig +short nextcloud.${DOMAIN}          # must be the LAN/Tailscale address
dig +short archlinux.org                 # must resolve via the external resolver
resolvectl query archlinux.org
```

If the host does not use systemd-resolved, **stop and document** the actual
resolver before configuring split DNS; do not assume.

### 4.5 DNS service restart recovery

After restarting Technitium, verify:

- `dig @${LAN_SERVER_IP} nextcloud.${DOMAIN}` answers from a LAN client;
- a Tailscale client still gets the Tailscale answer;
- the host still resolves external names (no accidental dependency);
- Caddy certificate renewal still works (DNS-01 uses Cloudflare API, not
  Technitium);
- no stale cache serves a wrong answer (`resolvectl flush-caches` on clients).

---

## 5. Caddy

### 5.1 Build and installation

The distribution Caddy does not include the Cloudflare DNS provider. Build the
official module set with `xcaddy` at a pinned version:

```bash
# Build tooling is approved only for Phase 5.
go install github.com/caddyserver/xcaddy/cmd/xcaddy@<pinned_xcaddy_version>
xcaddy build <pinned_caddy_version> \
  --with github.com/caddy-dns/cloudflare@<pinned_module_version> \
  --output /usr/local/bin/caddy
/usr/local/bin/caddy version
/usr/local/bin/caddy list-modules | grep dns.providers.cloudflare
```

`caddy add-package` is officially documented but marked **experimental**; it is
not the primary method here. Third-party module usage is limited to this
officially maintained provider and is recorded in `verification.md` with source,
version, maintenance status and risk.

The distro package may also be installed for its unit/user skeleton, but the
service must run the built binary. Updating Caddy means rebuilding with pinned
versions and repeating the verification — never an unreviewed `go install`
upgrade.

### 5.2 Service hardening

`configs/systemd/caddy.service` defines:

- `User=`/`Group=` = the network account (or `caddy`, decision C2);
- `AmbientCapabilities=CAP_NET_BIND_SERVICE`, `CapabilityBoundingSet=` same;
- `NoNewPrivileges=yes`, `ProtectSystem=strict`, `ProtectHome=yes`,
  `PrivateTmp=yes`, `PrivateDevices=yes`;
- `ReadWritePaths=/var/lib/caddy` (state/certificates) and `/var/log/caddy`
  only if file logging is enabled;
- `Restart=on-failure`, `RestartSec=3s`, `LimitNOFILE=65536`;
- `EnvironmentFile=/etc/caddy/env` (mode `0640 root:<caddy group>`) for
  `CF_DNS_API_TOKEN`, `ACME_EMAIL`, `LAN_SUBNET`, `TAILSCALE_CIDR`;
- `ExecStart=/usr/local/bin/caddy run --config /etc/caddy/Caddyfile --adapter caddyfile`.

Journald handles rotation; no unmanaged log file growth. If file access logs are
enabled, a logrotate configuration must be added in the same change.

### 5.3 Trusted proxies and real client IP

Caddy is the only proxy applications see. Two proxies exist in front of it:

1. **cloudflared** on `127.0.0.1` → Caddy, forwarding the real client in
   `CF-Connecting-IP`;
2. **LAN/Tailscale clients** connecting directly.

Caddy must trust headers only from loopback:

```caddyfile
{
    admin 127.0.0.1:2019
    email {$ACME_EMAIL}
    trusted_proxies static 127.0.0.1/32 ::1/128
    client_ip_headers CF-Connecting-IP
}
```

`trusted_proxies` / `client_ip_headers` are Caddy 2.8+ global options; verify
with `caddy validate` for the pinned version. Applications then receive
`X-Forwarded-For` with the real client and `X-Forwarded-Proto: https`.

**To be check from server:** the source address a container sees for a request
arriving through a published `127.0.0.1` port (rootless pasta may preserve
`127.0.0.1` or present a gateway address). Set the app trusted-proxy value to
the observed address, not to a guessed CIDR:

```bash
# Temporary diagnostic on a test path; remove afterwards.
sudo -u podman podman logs -f <app> | grep -E '127\.0\.0\.1|10\.|remote'
```

### 5.4 Site policy

`configs/caddy/Caddyfile` implements:

- per-host TLS with DNS-01 (`tls { dns cloudflare {$CF_DNS_API_TOKEN} }`) — no
  HTTP-01 dependency and no public record needed for internal-only apps;
- internal-only sites restricted to `${LAN_SUBNET}` and `${TAILSCALE_CIDR}`
  (defense in depth; public IPs are refused even if a route is misconfigured);
- Nextcloud and BentoPDF are the two publicly routed sites; BentoPDF is
  protected by Access at Cloudflare, Nextcloud is not (decision C1);
- no site block for Prometheus, Alertmanager or Cockpit;
- access logging to journald in JSON with sensitive headers not logged;
- `X-Forwarded-Proto: https` preserved/forced for the Tunnel origin;
- request body limits on BentoPDF and generous but bounded limits on Nextcloud;
- rate limiting on BentoPDF: **Pending** (see §9.3).

TLS-ALPN/HTTP challenges are disabled in favor of DNS-01; port 80 remains for
redirect and for ACME if a future site needs it.

### 5.5 Reload and rollback

```bash
/usr/local/bin/caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
sudo systemctl reload caddy      # or: caddy reload --config ...
sudo systemctl status caddy --no-pager
sudo journalctl -u caddy -n 100 --no-pager
```

Keep the previous Caddyfile as `/etc/caddy/Caddyfile.previous`; rollback is a
copy + validate + reload. A Caddyfile that fails validation must never replace
the live file.

---

## 6. Cloudflare Tunnel

### 6.1 Creation (Dashboard, remote-managed)

1. Cloudflare Dashboard → **Networking → Tunnels**.
2. Create a tunnel of type **Cloudflared**, name it (e.g. `homelab`).
3. Choose the **remote-managed** configuration; do **not** run
   `cloudflared tunnel create` on the server.
4. Copy the tunnel **token** once; store it at
   `/etc/cloudflared/cloudflared.env` as `TUNNEL_TOKEN=...`, mode `0600`,
   `root:<cloudflared group> 0640`.
5. Add **Public Hostnames** only for services approved in the exposure matrix:
   - `nextcloud.${DOMAIN}` → `https://127.0.0.1:443`,
     origin server name `nextcloud.${DOMAIN}` (C1, no Access);
   - `bentopdf.${DOMAIN}` → `https://127.0.0.1:443`,
     origin server name `bentopdf.${DOMAIN}` (Cloudflare Access required);
   - catch-all/default behaviour: no route, so unknown hostnames return 404.
6. Never add `vaultwarden`, `jellyfin`, `paperless`, `grafana`, `prometheus`,
   `technitium` or `cockpit` routes unless a new decision changes the matrix.

The origin **must** be Caddy. A route to `http://127.0.0.1:18082` (Nextcloud) or
any container port is a security defect: it bypasses Caddy's headers, access
policy and TLS.

The Dashboard supports the origin-server-name field (decision C12), so both
routes use HTTPS to Caddy with SNI = the official hostname. No HTTP fallback and
no TLS verification bypass exists in the delivered Caddyfile.

### 6.2 Service

`configs/systemd/cloudflared.service` runs:

```ini
ExecStart=/usr/bin/cloudflared --no-autoupdate tunnel run
EnvironmentFile=/etc/cloudflared/cloudflared.env
User=... (network/cloudflared)
```

`--no-autoupdate` makes upgrades explicit and reviewed. The official
`cloudflared service install <token>` is not used because it writes the token
into a unit file and does not match the account/hardening model; the token stays
in a `0600` environment file. This is a documented deviation with the same
outbound-only behavior.

### 6.3 Verification

```bash
sudo systemctl status cloudflared --no-pager
sudo journalctl -u cloudflared -n 100 --no-pager | grep -iE 'registered|connector|error'
sudo ss -lntup | grep cloudflared        # must show no listening port
curl -sS -o /dev/null -w '%{http_code}\n' https://bentopdf.${DOMAIN}
```

- cloudflared must not listen on any port;
- the tunnel shows *Healthy* in the Dashboard;
- each approved public hostname resolves and works;
- a request to an unpublished hostname does not reach an application
  (`curl` must fail at Cloudflare, not at the app);
- stopping cloudflared must not affect LAN/Tailscale access.

---

## 7. Cloudflare Access

Purpose: the only Access-protected public application (BentoPDF) must require
authentication. Nextcloud is public without Access (C1) and relies on its own
login and brute-force controls. Access protects traffic **through Cloudflare**;
LAN/Tailscale direct access is not gated by it (and must not be broken by it).

### 7.1 Configuration

1. Zero Trust → **Access controls → Applications → Add an application →
   Self-hosted and private**.
2. Application domain: `bentopdf.${DOMAIN}`.
3. Add an **Allow** policy limited to the user's identity (email/IdP group).
   Access is deny-by-default: no policy ⇒ no access.
4. Configure the identity provider (one-time PIN to the user's email is the
   minimum; an SSO provider is acceptable).
5. Enable the application; confirm the Access application covers exactly this
   hostname and no wildcard that would accidentally protect or expose others.

### 7.2 Tests

| Test | Expected |
|---|---|
| `curl -I https://bentopdf.${DOMAIN}` without a session | redirect to Access login / 302, no app content |
| Browser without session | Access login page |
| Browser with authorized identity | BentoPDF UI |
| LAN client (direct to Caddy, no Access) | works; must not be redirected to Access |
| Tailscale client | works |
| Unpublished hostname (`vaultwarden.${DOMAIN}` from the Internet) | does not resolve to a Tunnel route / no app response |
| Another hostname attempted via the tunnel | rejected |

Document the Access application ID/name in `acceptance.md`. A change to the
policy is a security change and is recorded.

---

## 8. Monitoring network (decision C8)

**Decision (2026-12-06): all monitoring containers join `monitoring-network`.**
The network uses the fixed subnet `${MONITORING_SUBNET}` (default
`10.89.0.0/24`; verify it does not collide with the LAN during Phase 0).

| Component | Network | Listener / publish |
|---|---|---|
| Prometheus | `monitoring-network` | `0.0.0.0:9090` inside; `127.0.0.1:19090` host publish for debugging |
| Grafana | `monitoring-network` | `0.0.0.0:3000` inside; `127.0.0.1:13000` host publish for Caddy |
| Alertmanager | `monitoring-network` | `0.0.0.0:9093` inside; `127.0.0.1:19093` host publish for debugging |
| postgres_exporter | `backend-network` + `monitoring-network` | `0.0.0.0:9187` inside; no host publish |
| Native exporters (node, blackbox, systemd, smartctl, podman) | host | `${LAN_SERVER_IP}:<port>`; firewalld allows only `${MONITORING_SUBNET}` |

Prometheus scrapes `postgres-exporter:9187` and `alertmanager:9093` by container
DNS, and native exporters at `${LAN_SERVER_IP}:9100/9115/9558/9633/9882`. The
`homelab-monitoring` firewalld zone opens exactly those five ports to
`${MONITORING_SUBNET}`. Grafana's datasource is `http://prometheus:9090`.

Security trade-off: the native exporters no longer bind loopback; they bind the
LAN address and rely on the drop-by-default firewall plus the source-restricted
monitoring zone. This is the explicitly chosen C8 design, not an accidental
exposure. Verify:

```bash
sudo -u podman podman network inspect monitoring-network
sudo firewall-cmd --zone=homelab-monitoring --list-all
# From a throwaway container on the monitoring network:
sudo -u podman podman run --rm --network monitoring-network <curl-image> \
  -sS -m 3 http://${LAN_SERVER_IP}:9100/metrics | head
# From the LAN (must time out / be refused):
curl -sS -m 3 http://${LAN_SERVER_IP}:9100/metrics && echo "EXPOSED (bad)"
```

If the source-restricted rule does not match rootless Podman traffic on this
host, stop and record it: do not open the exporter ports to the LAN or switch
back to host networking without a new decision.

---

## 9. TLS

### 9.1 Certificate issuance

- Caddy obtains one certificate per official hostname from the public ACME CA
  using **DNS-01** and the Cloudflare provider.
- Required API token permissions are scoped to `${CLOUDFLARE_ZONE}`:
  `Zone.Zone:Read` **and** `Zone.DNS:Edit` (the provider requires both for a
  single-token setup; do not substitute a global token).
- The token is stored only in `/etc/caddy/env`; it is never in the Caddyfile,
  Git or logs.
- Renewal is automatic; alerts cover expiry via blackbox TLS probing.

Creating the DNS API token (do this once, then store it as a secret file):

1. Cloudflare Dashboard → **My Profile → API Tokens → Create Token**.
2. Use a custom token, not a global key.
3. Permissions: **Zone → Zone → Read** and **Zone → DNS → Edit**.
4. Zone Resources: include **only** `${CLOUDFLARE_ZONE}`.
5. Create, copy the token once, and write it to `/etc/caddy/env` as
   `CF_DNS_API_TOKEN=...` (mode `0640`); never to Git or the Caddyfile.
6. Verify with `caddy validate` and a certificate issuance test; the token is
   different from the Email Sending token.

### 9.2 Paths

| Segment | TLS |
|---|---|
| Client → Cloudflare edge | Cloudflare universal certificate for `${DOMAIN}` |
| Cloudflare → cloudflared | Cloudflare's encrypted tunnel (outbound) |
| cloudflared → Caddy | HTTPS to `127.0.0.1:443`, public certificate validated with SNI = hostname |
| LAN/Tailscale client → Caddy | same public certificate, validated by the client |
| Caddy → application | plain HTTP over loopback; applications are told the external scheme via `X-Forwarded-Proto` |

No `InsecureSkipVerify`, no `tls_insecure_skip_verify`, no "Full (non-strict)"
setting as a workaround. If a certificate error occurs, the cause is diagnosed
(SNI, DNS-01 token, clock, CAA), not bypassed.

### 9.3 Rate limiting and request limits (BentoPDF)

- Request body limit: Caddy `request_body` with a documented maximum; the value
  is chosen after checking Cloudflare's plan limit (§10).
- Rate limiting: **Pending**. Options, in order of preference:
  1. Cloudflare rate-limiting rules on the BentoPDF hostname (plan-dependent;
     verify the current plan supports it);
  2. the `caddy-ratelimit` module built into the same pinned Caddy binary
     (third-party module; source, maintenance and risk must be recorded before
     adding it);
  3. no HTTP rate limit, with Cloudflare Access as the primary abuse control and
     container resource limits as the backstop — accepted only if the user
     explicitly accepts the risk.

The BentoPDF container and Caddy site are ready, but its **public** enablement
remains gated on this decision (or an explicit, recorded risk acceptance). This
is a hard gate for the Tunnel route, not for LAN/Tailscale use.

---

## 10. Cloudflare plan limits and large uploads

Officially documented maximum request body sizes (verify the actual plan in the
Dashboard on deployment day):

| Plan | Max upload size |
|---|---:|
| Free | 100 MB |
| Pro | 100 MB |
| Business | 200 MB |
| Enterprise | up to 5 GB (adjustable) |

These are Cloudflare edge limits, not application limits. They apply only to
traffic through the Tunnel. LAN/Tailscale traffic through Caddy is not subject
to them.

Nextcloud policy:

- large files should use LAN/Tailscale direct access;
- public access is **enabled** (C1) and must be tested with the same large
  files; the Cloudflare plan limit is recorded;
- do not assume chunked upload bypasses the proxy; test it;
- Caddy's request body limit must be ≥ the intended Cloudflare limit, and
  Nextcloud/PHP limits must be tuned consistently (`client_max_body_size`
  equivalent, PHP upload limits, Nextcloud `max_chunk_size`).

Test matrix (record results in `acceptance.md`):

| Client | Small file | ~99 MB | > 100 MB | Chunked/desktop |
|---|---|---|---|---|
| Browser on LAN | | | | |
| Browser via Tunnel (Nextcloud, C1) | | | | |
| Android app via LAN | | | | |
| Android app via Tailscale | | | | |
| Desktop sync client | | | | |

---

## 11. Tailscale

### 11.1 Console configuration

- Install Tailscale on the server and authenticate.
- Tailscale admin console → **DNS**:
  - add a **Split DNS** nameserver: `${TAILSCALE_SERVER_IP}` (or the tailnet
    name of the server) for `home.arpa` and `${DOMAIN}`;
  - ensure **Override local DNS** is not enabled globally unless the user wants
    all tailnet DNS to use Technitium;
  - no Exit Node is configured or required.
- ACL/Grants must allow the tailnet devices to reach `53/udp`, `53/tcp` and
  `443/tcp` on the server; deny everything else by default.
- Android devices install the Tailscale app and use the same split DNS.

Example grant shape (**Advice**, adapt to the user's tailnet policy):

```json
{
  "grants": [
    {
      "src": ["autogroup:member"],
      "dst": ["${TAILSCALE_SERVER_IP}"],
      "ip": ["tcp:443", "udp:53", "tcp:53"]
    }
  ]
}
```

### 11.2 Split horizon for tailnet clients

Technitium must answer app names with `${TAILSCALE_SERVER_IP}` for clients whose
source address is in the tailnet (`100.64.0.0/10`), and with
`${LAN_SERVER_IP}` for LAN clients. This is the split-horizon requirement; if
Technitium cannot distinguish the groups, Tailscale split DNS can instead point
the names at the Tailscale address, at the cost of one extra record set. Record
the chosen mechanism.

### 11.3 Verification

```bash
tailscale status
tailscale ip -4
# On an Android/other tailnet client:
#   nslookup nextcloud.${DOMAIN}  -> ${TAILSCALE_SERVER_IP}
#   open https://nextcloud.${DOMAIN}
```

No Exit Node is enabled; a tailnet client outside the LAN must still reach the
app through the Tailscale interface.

---

## 12. Public exposure verification (hard gate)

| Hostname | Public DNS record | Tunnel route | Access | LAN/Tailscale |
|---|---|---|---|---|
| `bentopdf.${DOMAIN}` | proxied CNAME to the tunnel | yes → Caddy | **required** | direct |
| `vaultwarden.${DOMAIN}` | none | none | n/a | direct |
| `nextcloud.${DOMAIN}` | proxied CNAME to the tunnel | yes → Caddy | **not used** (C1) | direct |
| `jellyfin.${DOMAIN}` | none | none | n/a | direct |
| `paperless.${DOMAIN}` | none | none | n/a | direct |
| `grafana.${DOMAIN}` | none | none | n/a | direct via Caddy |
| `technitium.${DOMAIN}` | none | none | n/a | direct via Caddy |
| `prometheus`, `alertmanager` | none | none | n/a | not proxied |
| Cockpit | none | none | n/a | `https://${LAN_SERVER_IP}:9090` |

Verification commands (run from outside the LAN, e.g. mobile data):

```bash
for h in vaultwarden jellyfin paperless grafana technitium prometheus; do
  printf '%s: ' "$h.${DOMAIN}"; curl -sS -o /dev/null -m 8 -w '%{http_code}\n' "https://$h.${DOMAIN}" || echo blocked
done
# These two are expected to answer:
curl -sS -o /dev/null -w 'nextcloud %{http_code}\n' https://nextcloud.${DOMAIN}
curl -sS -o /dev/null -w 'bentopdf %{http_code}\n' https://bentopdf.${DOMAIN}   # expect Access redirect
```

An unexpected 200 is a stop-the-line finding.

---

## 13. Network acceptance checklist

- [ ] `ss -lntup` matches the port map; no unexpected 0.0.0.0 listener.
- [ ] firewalld default zone is `drop`; only documented services/ports open.
- [ ] `backend-network` has no published port and no route from the host.
- [ ] Databases and Valkey are unreachable from the host and LAN.
- [ ] Caddy listens on 80/443 and validates with the pinned binary.
- [ ] `cloudflared` has no listener and a healthy tunnel.
- [ ] Only Nextcloud and BentoPDF are routed; all other names fail closed.
- [ ] Nextcloud is reachable publicly without Access (C1) and its login works.
- [ ] BentoPDF requires Access; no other name is public.
- [ ] `monitoring-network` exists and Prometheus/Grafana/Alertmanager are on it.
- [ ] Native exporter ports are allowed only from `${MONITORING_SUBNET}`.
- [ ] Prometheus can scrape `${LAN_SERVER_IP}` exporters and `postgres-exporter`.
- [ ] LAN resolves every official hostname to `${LAN_SERVER_IP}`.
- [ ] Tailscale resolves to `${TAILSCALE_SERVER_IP}` and loads HTTPS.
- [ ] Host resolves external names without Technitium.
- [ ] `.home.arpa` resolves; no DNS forwarding loop.
- [ ] Technitium restart is survived by clients (re-query succeeds).
- [ ] TLS chain validates on LAN, Tailscale and public paths.
- [ ] No TLS verification is globally disabled anywhere.
- [ ] Real client IP reaches the applications (or the limitation is documented).
- [ ] Cloudflare plan upload limit recorded; Nextcloud upload tests completed.
- [ ] Cloudflare Email/DNS tokens are distinct and least-privilege.
