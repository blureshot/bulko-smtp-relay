# bulko-smtp-relay Helm chart

Runs [bulko-smtp-relay](https://github.com/blureshot/bulko-smtp-relay): a small Postfix relay that accepts plain SMTP on port 25 from the networks you allow and forwards the mail to [Bulko](https://bulko.io/?utm_source=artifacthub&utm_medium=registry&utm_campaign=smtp_relay) (`smtp.bulko.io`) over TLS with authentication. Use it for printers, scanners, NAS boxes and legacy applications that cannot do modern SMTP (for example after Microsoft 365 turns off SMTP AUTH Basic authentication).

You need a Bulko SMTP username and password and a sending domain verified in your Bulko account.

```bash
helm repo add bulko https://blureshot.github.io/bulko-smtp-relay
helm install relay bulko/bulko-smtp-relay \
  --set bulko.username=YOUR_SMTP_USERNAME \
  --set bulko.password=YOUR_SMTP_PASSWORD \
  --set relay.allowedNetworks=10.42.0.0/16 \
  --set relay.fromRewrite=scanner@yourdomain.com
```

Or keep the credentials in your own Secret with `bulko.existingSecret` (keys `username` and `password`).

`relay.allowedNetworks` is required. The container refuses to start with an empty value or a catch-all range, so it can never become an open relay. Allow the pod network for in-cluster clients; for clients outside the cluster, use a `LoadBalancer` or `NodePort` Service with `service.externalTrafficPolicy=Local` and allow their LAN range. Never expose port 25 to the internet.

| Value | Default | Description |
|---|---|---|
| `bulko.username`, `bulko.password` | empty | Bulko SMTP credentials (rendered into a Secret) |
| `bulko.existingSecret` | empty | Use an existing Secret instead (`existingSecretUserKey`, `existingSecretPasswordKey`) |
| `bulko.port` | `587` | Upstream port: 587, 465 or 2525 |
| `relay.allowedNetworks` | required | IPs or CIDRs allowed to relay |
| `relay.fromRewrite` | empty | Rewrite sender and From to an address on a verified domain |
| `relay.messageSizeLimit` | `26214400` | Maximum message size in bytes |
| `relay.localTls`, `relay.localTlsLegacy` | `false` | Offer TLS to LAN clients with a self-signed certificate; allow TLS 1.0/1.1 for old devices |
| `service.type`, `service.port` | `ClusterIP`, `25` | Service for the relay |
| `persistence.enabled`, `persistence.size` | `false`, `1Gi` | Keep the queue across restarts |

Full documentation, troubleshooting and the image: <https://github.com/blureshot/bulko-smtp-relay>. Bulko: <https://bulko.io/?utm_source=artifacthub&utm_medium=registry&utm_campaign=smtp_relay>.
