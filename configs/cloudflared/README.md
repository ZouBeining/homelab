# cloudflared

The Tunnel is **remote-managed**: its ingress rules live in the Cloudflare
Dashboard, so there is intentionally no local `config.yml` here.

Runtime file on the host:

```text
/etc/cloudflared/cloudflared.env   root:cloudflared 0640
TUNNEL_TOKEN=<token from the Dashboard>
```

`configs/systemd/cloudflared.service` loads that file and runs
`cloudflared --no-autoupdate tunnel run`. The token is never in a unit, in Git,
or in an argument.

Only these origins are allowed in the Dashboard:

```text
bentopdf.${DOMAIN} -> https://127.0.0.1:443   (origin server name: bentopdf.${DOMAIN})
```

No route may point at an application container port. See `docs/NETWORK.md` §6.
