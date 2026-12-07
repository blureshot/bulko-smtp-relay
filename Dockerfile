FROM alpine:3.21

ARG VERSION=dev
ARG REVISION=unknown
ARG BUILD_DATE=unknown

LABEL org.opencontainers.image.title="bulko-smtp-relay" \
      org.opencontainers.image.description="Local SMTP relay for printers, scanners, NAS and legacy apps: accepts plain SMTP on the LAN and forwards it to smtp.bulko.io over TLS with authentication." \
      org.opencontainers.image.url="https://bulko.io/?utm_source=github&utm_medium=docker&utm_campaign=smtp_relay" \
      org.opencontainers.image.documentation="https://github.com/blureshot/bulko-smtp-relay#readme" \
      org.opencontainers.image.source="https://github.com/blureshot/bulko-smtp-relay" \
      org.opencontainers.image.vendor="Bulko" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      io.artifacthub.package.readme-url="https://raw.githubusercontent.com/blureshot/bulko-smtp-relay/main/README.md" \
      io.artifacthub.package.license="MIT" \
      io.artifacthub.package.keywords="smtp,relay,postfix,printer,scanner,nas,microsoft-365,smtp-relay" \
      io.artifacthub.package.maintainers='[{"name":"Bulko","email":"support@bulko.io"}]'

RUN apk add --no-cache postfix cyrus-sasl cyrus-sasl-login ca-certificates openssl tzdata \
 && rm -f /etc/postfix/main.cf /etc/postfix/master.cf.orig \
 && mkdir -p /etc/postfix/tls

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY healthcheck.sh /usr/local/bin/healthcheck.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/bin/healthcheck.sh

EXPOSE 25 587
VOLUME ["/var/spool/postfix"]

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD /usr/local/bin/healthcheck.sh

STOPSIGNAL SIGTERM
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
