# bulko-smtp-relay

A small local SMTP relay in a Docker container. Printers, scanners (MFPs), NAS boxes and legacy applications that can only speak plain SMTP on port 25 (no TLS 1.2, no authentication) send to it on your LAN. It forwards everything to the [Bulko SMTP relay](https://bulko.io/?utm_source=github&utm_medium=docker&utm_campaign=smtp_relay) (`smtp.bulko.io`) over TLS with your Bulko SMTP username and password.

```
printer / NAS / old app  --(plain SMTP :25, LAN only)-->  bulko-smtp-relay  --(STARTTLS :587 + AUTH)-->  smtp.bulko.io
```

## Why

Microsoft 365 turns off SMTP AUTH Basic authentication by default at the end of December 2026, so devices that sent through `smtp.office365.com` stop working. Many older devices also cannot negotiate TLS 1.2, so they cannot talk to a modern provider directly. Put this container between the device and the internet: the device keeps its old, simple settings, and the container handles TLS and authentication upstream.

This project is independent. It is not made, endorsed or sponsored by Microsoft or by any printer vendor; product names are used only to describe compatibility problems.

Step-by-step device guides: [Microsoft 365 Basic Auth shutdown](https://bulko.io/en/smtp-relay/microsoft-365-basic-auth/?utm_source=github&utm_medium=docker&utm_campaign=smtp_relay), [HP printers](https://bulko.io/en/smtp-relay/hp/?utm_source=github&utm_medium=docker&utm_campaign=smtp_relay), [IIS](https://bulko.io/en/smtp-relay/iis/?utm_source=github&utm_medium=docker&utm_campaign=smtp_relay).

## Quick start

You need a Bulko SMTP username and password and at least one sending domain verified in your Bulko account ([get started](https://bulko.io/?utm_source=github&utm_medium=docker&utm_campaign=smtp_relay)).

```bash
docker run -d --name bulko-smtp-relay --restart unless-stopped \
  -p 25:25 \
  -e BULKO_SMTP_USER='your-smtp-username' \
  -e BULKO_SMTP_PASS='your-smtp-password' \
  -e ALLOWED_NETWORKS='192.168.1.0/24' \
  -e FROM_REWRITE='scanner@yourdomain.com' \
  ghcr.io/blureshot/bulko-smtp-relay:latest
```

Or with Docker Compose and Docker secrets, see [docker-compose.yml](docker-compose.yml).

The same image is on Docker Hub as [`bulkoio/smtp-relay`](https://hub.docker.com/r/bulkoio/smtp-relay) (`docker run ... bulkoio/smtp-relay:latest`).

Images are published for `linux/amd64`, `linux/arm64` and `linux/arm/v7` (Raspberry Pi, Synology and similar).

### Printer / scanner settings

| Setting | Value |
|---|---|
| SMTP server | IP address of the Docker host, for example `192.168.1.10` |
| Port | `25` |
| Encryption / SSL / TLS | none / off |
| Authentication (SMTP AUTH) | off, no username or password |
| Sender / "From" address | any address (set `FROM_REWRITE`, see below) |

### Kubernetes (Helm)

```bash
helm repo add bulko https://blureshot.github.io/bulko-smtp-relay
helm install relay bulko/bulko-smtp-relay \
  --set bulko.username=YOUR_SMTP_USERNAME --set bulko.password=YOUR_SMTP_PASSWORD \
  --set relay.allowedNetworks=10.42.0.0/16
```

The chart is documented in [charts/bulko-smtp-relay](charts/bulko-smtp-relay/README.md).

### Unraid

An Unraid Docker template is in [unraid/bulko-smtp-relay.xml](unraid/bulko-smtp-relay.xml) (also at <https://github.com/blureshot/unraid-bulko>).

## Configuration

| Variable | Default | Description |
|---|---|---|
| `BULKO_SMTP_USER` / `BULKO_SMTP_USER_FILE` | required | Bulko SMTP username (or a file with it, for Docker secrets) |
| `BULKO_SMTP_PASS` / `BULKO_SMTP_PASS_FILE` | required | Bulko SMTP password (or a file) |
| `ALLOWED_NETWORKS` | required | Comma separated IPs or CIDRs allowed to relay, for example `192.168.1.0/24,10.0.5.7`. Empty, `0.0.0.0/0` and other very wide ranges make the container refuse to start. |
| `BULKO_SMTP_PORT` | `587` | `587` (STARTTLS), `465` (implicit TLS) or `2525` (STARTTLS) |
| `FROM_REWRITE` | empty | Rewrite the envelope sender and the header From address of every message to this address |
| `MESSAGE_SIZE_LIMIT` | `26214400` | Maximum message size in bytes |
| `LOCAL_TLS` | `false` | Also offer STARTTLS on port 25, STARTTLS-only on 587 and implicit TLS on 465 to LAN clients, with a self-signed certificate generated on first start (persist `/etc/postfix/tls` to keep it) |
| `LOCAL_TLS_LEGACY` | `false` | With `LOCAL_TLS`, also allow TLS 1.0/1.1 and weak ciphers for very old devices. Only on a trusted LAN. |
| `RELAY_HOSTNAME` | `bulko-smtp-relay.local` | Name the relay uses in its banner and Received headers |
| `BULKO_SMTP_HOST` | `smtp.bulko.io` | Upstream host (only change for testing) |
| `BULKO_TLS_VERIFY` | `true` | Verify the upstream certificate. Set `false` only against a test server. |

Upstream connections require TLS 1.2 or newer and verify the certificate of `smtp.bulko.io`.

Logs go to stdout (`docker logs bulko-smtp-relay`). The queue lives in `/var/spool/postfix`; mount a volume there to keep queued mail across container recreation. A Docker `HEALTHCHECK` is built in.

### Verified From address (`FROM_REWRITE`)

Bulko accepts mail only from addresses on domains that are verified in your Bulko account. Printers usually send as something like `MFP-3F2A@printer.local`, which Bulko refuses. Set `FROM_REWRITE=scanner@yourdomain.com` (a domain you verified at <https://bulko.io/en/sending-domains/?utm_source=github&utm_medium=docker&utm_campaign=smtp_relay>) and every message leaves with that sender.

## Security notes

- An open relay gets abused within hours. The container only accepts mail from `ALLOWED_NETWORKS` and rejects everyone else, and it will not start without that variable or with a catch-all range.
- Do not publish port 25 to the internet. Bind it to your LAN address (`-p 192.168.1.10:25:25`) and block it at your firewall.
- Docker networking can change the source address the relay sees. With the default bridge network and a published port, LAN clients normally keep their own IP; connections from the Docker host itself arrive from the bridge gateway (for example `172.17.0.1`), and some setups (Docker Desktop, rootless Docker) rewrite every client to the gateway address. If your devices get `554 5.7.1 Relay access denied`, check `docker logs` for the address shown in `connect from ...` and allow it, or use `network_mode: host`.
- Plain port 25 inside your LAN is unencrypted by design (the devices cannot do better). Keep the relay and the devices on a network you trust.
- Your Bulko credentials are stored inside the container only (root-only file). Prefer `*_FILE` variables with Docker secrets over plain environment variables.
- The Postfix master process runs as root inside the container, as Postfix requires; its workers run as the unprivileged `postfix` user.

## Troubleshooting

Upstream errors appear in `docker logs bulko-smtp-relay` as `status=bounced` or `status=deferred`. The device itself gets "250 queued" first, because delivery is asynchronous, so always check the logs.

| Upstream response | Meaning and fix |
|---|---|
| `535 Authentication failed` | Wrong `BULKO_SMTP_USER` / `BULKO_SMTP_PASS`. Copy them again from your Bulko account; watch for trailing spaces and newlines in secret files. |
| `530 Authentication required` | The upstream did not get credentials, or the connection is not authenticated. Check both variables are set and that `BULKO_SMTP_PORT` is one of 587, 465, 2525. |
| `550 5.7.1 From domain <domain> is not verified in your Bulko account. Verify it at https://bulko.io/en/sending-domains/` | The sender domain is not verified. Verify the domain, or set `FROM_REWRITE` to an address on a verified domain. |
| `554 5.7.1 Message rejected by content filter` | Bulko's content filter refused the message. Check the text for spam-like content or prohibited material, and see the [acceptable use policy](https://bulko.io/en/acceptable-use/?utm_source=github&utm_medium=docker&utm_campaign=smtp_relay). |
| `550 5.1.1 Recipient suppressed` | The recipient is on your suppression list after an earlier bounce or complaint. Fix the address or remove it from suppression in your account. |

Other checks:

- `554 5.7.1 Relay access denied` returned to the device: its IP is not in `ALLOWED_NETWORKS` (see the Docker networking note above).
- `Connection refused` from the device: port 25 is not published, or the container is unhealthy (`docker ps`).
- Test by hand: `swaks --server 192.168.1.10 --port 25 --from scanner@yourdomain.com --to you@example.com`.
- Outbound port 587 blocked by your ISP or firewall: use `BULKO_SMTP_PORT=2525` or `465`.

## Tests

`tests/run.sh` starts the image plus a fake upstream SMTP server (aiosmtpd with STARTTLS and AUTH) and checks that mail from an allowed network is relayed with AUTH over TLS, mail from a disallowed network is rejected, startup refuses empty or catch-all `ALLOWED_NETWORKS`, `FROM_REWRITE` works, Docker secrets work and local TLS on 587 works. It runs in CI on every push.

## License

MIT, see [LICENSE](LICENSE).

Made by [Bulko](https://bulko.io/?utm_source=github&utm_medium=docker&utm_campaign=smtp_relay), SMTP relay for transactional and cold email.
