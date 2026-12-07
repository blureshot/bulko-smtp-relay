# bulko-smtp-relay

A small local SMTP relay in a Docker container. Printers, scanners (MFPs), NAS boxes and legacy applications that can only speak plain SMTP on port 25 (no TLS 1.2, no authentication) send to it on your LAN. It forwards everything to the [Bulko SMTP relay](https://bulko.io/?utm_source=dockerhub&utm_medium=registry&utm_campaign=smtp_relay) (`smtp.bulko.io`) over TLS with your Bulko SMTP username and password.

```
printer / NAS / old app  --(plain SMTP :25, LAN only)-->  bulko-smtp-relay  --(STARTTLS :587 + AUTH)-->  smtp.bulko.io
```

Microsoft 365 turns off SMTP AUTH Basic authentication by default at the end of December 2026, so devices that sent through `smtp.office365.com` stop working. Put this container between the device and the internet: the device keeps its old settings and the container handles TLS and authentication upstream.

This project is independent. It is not made, endorsed or sponsored by Microsoft or by any printer vendor.

## Quick start

You need a Bulko SMTP username and password and at least one sending domain verified in your Bulko account ([get started](https://bulko.io/?utm_source=dockerhub&utm_medium=registry&utm_campaign=smtp_relay)).

```bash
docker run -d --name bulko-smtp-relay --restart unless-stopped \
  -p 25:25 \
  -e BULKO_SMTP_USER='your-smtp-username' \
  -e BULKO_SMTP_PASS='your-smtp-password' \
  -e ALLOWED_NETWORKS='192.168.1.0/24' \
  -e FROM_REWRITE='scanner@yourdomain.com' \
  bulkoio/smtp-relay:latest
```

Point the device at the IP of the Docker host, port 25, no encryption, no authentication.

Tags: `latest` and `1.0.0`, multi-arch (`linux/amd64`, `linux/arm64`, `linux/arm/v7`: Raspberry Pi, Synology and similar). The same image is also at `ghcr.io/blureshot/bulko-smtp-relay`.

## Main settings

| Variable | Default | Description |
|---|---|---|
| `BULKO_SMTP_USER` / `BULKO_SMTP_PASS` | required | Bulko SMTP credentials (or `*_FILE` variables for Docker secrets) |
| `ALLOWED_NETWORKS` | required | IPs or CIDRs allowed to relay, for example `192.168.1.0/24`. The container refuses to start when empty or when set to a catch-all range, so it is never an open relay. |
| `FROM_REWRITE` | empty | Rewrite the sender of every message to an address on a domain verified in your Bulko account |
| `BULKO_SMTP_PORT` | `587` | `587` (STARTTLS), `465` (implicit TLS) or `2525` |
| `LOCAL_TLS` | `false` | Also offer TLS to LAN clients with a self-signed certificate |

Mount a volume on `/var/spool/postfix` to keep queued mail across container recreation. Do not publish port 25 to the internet: bind it to your LAN address and block it at your firewall.

## More

- Full documentation, all variables, security notes and troubleshooting: <https://github.com/blureshot/bulko-smtp-relay>
- Docker Compose with Docker secrets, Helm chart for Kubernetes and an Unraid template are in the same repository.
- Device guides: [Microsoft 365 Basic Auth shutdown](https://bulko.io/en/smtp-relay/microsoft-365-basic-auth/?utm_source=dockerhub&utm_medium=registry&utm_campaign=smtp_relay), [HP printers](https://bulko.io/en/smtp-relay/hp/?utm_source=dockerhub&utm_medium=registry&utm_campaign=smtp_relay), [IIS](https://bulko.io/en/smtp-relay/iis/?utm_source=dockerhub&utm_medium=registry&utm_campaign=smtp_relay)

MIT licensed. Made by [Bulko](https://bulko.io/?utm_source=dockerhub&utm_medium=registry&utm_campaign=smtp_relay), SMTP relay for transactional and cold email.
