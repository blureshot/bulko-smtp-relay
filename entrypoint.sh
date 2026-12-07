#!/bin/sh
# bulko-smtp-relay entrypoint: validate env, render postfix config, run postfix in the foreground.
set -eu

die() { echo "bulko-smtp-relay: ERROR: $*" >&2; exit 1; }
log() { echo "bulko-smtp-relay: $*"; }

# Read VAR from VAR_FILE (Docker secrets) when VAR is not set.
file_env() {
  var="$1"; fvar="${1}_FILE"
  eval "val=\${$var:-}"
  eval "fval=\${$fvar:-}"
  if [ -n "$val" ] && [ -n "$fval" ]; then die "set either $var or $fvar, not both"; fi
  if [ -n "$fval" ]; then
    [ -r "$fval" ] || die "$fvar points to an unreadable file: $fval"
    val="$(cat "$fval")"
  fi
  export "$var=$val"
}

file_env BULKO_SMTP_USER
file_env BULKO_SMTP_PASS

BULKO_SMTP_HOST="${BULKO_SMTP_HOST:-smtp.bulko.io}"
BULKO_SMTP_PORT="${BULKO_SMTP_PORT:-587}"
BULKO_TLS_VERIFY="${BULKO_TLS_VERIFY:-true}"
ALLOWED_NETWORKS="${ALLOWED_NETWORKS:-}"
FROM_REWRITE="${FROM_REWRITE:-}"
MESSAGE_SIZE_LIMIT="${MESSAGE_SIZE_LIMIT:-26214400}"
LOCAL_TLS="${LOCAL_TLS:-false}"
LOCAL_TLS_LEGACY="${LOCAL_TLS_LEGACY:-false}"
RELAY_HOSTNAME="${RELAY_HOSTNAME:-bulko-smtp-relay.local}"

[ -n "$BULKO_SMTP_USER" ] || die "BULKO_SMTP_USER (or BULKO_SMTP_USER_FILE) is required"
[ -n "$BULKO_SMTP_PASS" ] || die "BULKO_SMTP_PASS (or BULKO_SMTP_PASS_FILE) is required"
case "$BULKO_SMTP_PORT" in
  587|2525) WRAPPER=no ;;
  465) WRAPPER=yes ;;
  *) [ "$BULKO_SMTP_HOST" != "smtp.bulko.io" ] || die "BULKO_SMTP_PORT must be 587, 465 or 2525 for smtp.bulko.io (got $BULKO_SMTP_PORT)"
     WRAPPER=no ;;
esac
case "$MESSAGE_SIZE_LIMIT" in ''|*[!0-9]*) die "MESSAGE_SIZE_LIMIT must be a number of bytes" ;; esac

# --- ALLOWED_NETWORKS: mandatory, never open ---------------------------------
[ -n "$ALLOWED_NETWORKS" ] || die "ALLOWED_NETWORKS is required (for example 192.168.1.0/24). Refusing to start to avoid an open relay."
NETS=""
for n in $(echo "$ALLOWED_NETWORKS" | tr ',' ' '); do
  case "$n" in
    0.0.0.0/0|0/0|::/0|0.0.0.0|::|0.0.0.0/[0-7]|::/[0-9]|::/[0-9][0-9]|::/1[0-9][0-9]) die "ALLOWED_NETWORKS entry '$n' is too broad (open relay). Use your LAN subnet, for example 192.168.1.0/24." ;;
  esac
  case "$n" in
    *[!0-9a-fA-F:./]*) die "ALLOWED_NETWORKS entry '$n' is not a valid IP or CIDR" ;;
  esac
  case "$n" in
    */*) pfx="${n#*/}"; case "$pfx" in ''|*[!0-9]*) die "ALLOWED_NETWORKS entry '$n' has an invalid prefix" ;; esac ;;
  esac
  case "$n" in
    *:*) NETS="$NETS [${n%%/*}]${n#"${n%%/*}"}" ;;
    *) NETS="$NETS $n" ;;
  esac
done
NETS="$(echo "$NETS" | sed 's/^ *//')"
[ -n "$NETS" ] || die "ALLOWED_NETWORKS has no usable entries"
# postfix wants a comma/space separated list; IPv6 literals are bracketed above.
MYNETWORKS="127.0.0.0/8 $NETS"

# FROM_REWRITE sanity
if [ -n "$FROM_REWRITE" ]; then
  echo "$FROM_REWRITE" | grep -Eq '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$' || die "FROM_REWRITE must be a plain email address, for example scanner@yourdomain.com"
fi

# --- Postfix config ------------------------------------------------------------
CF=/etc/postfix
mkdir -p /var/spool/postfix /var/lib/postfix
: > "$CF/main.cf"
[ -f "$CF/aliases" ] || echo "postmaster: root" > "$CF/aliases"
postalias "$CF/aliases" >/dev/null 2>&1 || true

# credentials (file is root-only)
umask 077
RELAY="[${BULKO_SMTP_HOST}]:${BULKO_SMTP_PORT}"
printf '%s %s:%s\n' "$RELAY" "$BULKO_SMTP_USER" "$BULKO_SMTP_PASS" > "$CF/sasl_passwd"
postmap "lmdb:$CF/sasl_passwd"
chmod 0600 "$CF/sasl_passwd" "$CF/sasl_passwd.lmdb"
umask 022

if [ "$BULKO_TLS_VERIFY" = "true" ]; then TLS_LEVEL="verify"; else TLS_LEVEL="encrypt"; log "WARNING: BULKO_TLS_VERIFY=false, upstream certificate is not verified (testing only)"; fi

cat > "$CF/main.cf" <<EOC
compatibility_level = 3.9
myhostname = ${RELAY_HOSTNAME}
mydomain = local
myorigin = ${RELAY_HOSTNAME}
inet_interfaces = all
inet_protocols = ipv4
mydestination = localhost
local_transport = discard:local delivery is disabled
alias_maps = lmdb:$CF/aliases
mynetworks = ${MYNETWORKS}
mynetworks_style = host
maillog_file = /dev/stdout
biff = no
append_dot_mydomain = no
recipient_delimiter =
message_size_limit = ${MESSAGE_SIZE_LIMIT}
mailbox_size_limit = 0
smtpd_banner = \$myhostname ESMTP bulko-smtp-relay
disable_vrfy_command = yes
smtpd_helo_required = no
smtpd_relay_restrictions = permit_mynetworks, reject
smtpd_recipient_restrictions = permit_mynetworks, reject
smtpd_client_restrictions = permit_mynetworks, reject
maximal_queue_lifetime = 1d
bounce_queue_lifetime = 1d
notify_classes =
2bounce_notice_recipient = postmaster
# upstream: Bulko
relayhost = ${RELAY}
smtp_sasl_auth_enable = yes
smtp_sasl_password_maps = lmdb:$CF/sasl_passwd
smtp_sasl_security_options = noanonymous
smtp_sasl_tls_security_options = noanonymous
smtp_sasl_mechanism_filter = plain, login
smtp_tls_security_level = ${TLS_LEVEL}
smtp_tls_wrappermode = ${WRAPPER}
smtp_tls_CAfile = /etc/ssl/certs/ca-certificates.crt
smtp_tls_verify_cert_match = hostname
smtp_tls_protocols = >=TLSv1.2
smtp_tls_mandatory_protocols = >=TLSv1.2
smtp_tls_loglevel = 1
smtp_address_preference = ipv4
smtp_connection_cache_on_demand = no
EOC

if [ -n "$FROM_REWRITE" ]; then
  # sender_canonical_maps rewrites envelope sender and header From/Sender/Return-Path.
  echo "/.+/ ${FROM_REWRITE}" > "$CF/sender_canonical"
  cat >> "$CF/main.cf" <<EOC
sender_canonical_maps = regexp:$CF/sender_canonical
local_header_rewrite_clients = static:all
EOC
  log "FROM_REWRITE active: all senders become ${FROM_REWRITE}"
fi

# master.cf
cat > "$CF/master.cf" <<EOC
smtp      inet  n       -       n       -       -       smtpd
pickup    unix  n       -       n       60      1       pickup
cleanup   unix  n       -       n       -       0       cleanup
qmgr      unix  n       -       n       300     1       qmgr
tlsmgr    unix  -       -       n       1000?   1       tlsmgr
rewrite   unix  -       -       n       -       -       trivial-rewrite
bounce    unix  -       -       n       -       0       bounce
defer     unix  -       -       n       -       0       bounce
trace     unix  -       -       n       -       0       bounce
verify    unix  -       -       n       -       1       verify
flush     unix  n       -       n       1000?   0       flush
proxymap  unix  -       -       n       -       -       proxymap
proxywrite unix -       -       n       -       1       proxymap
smtp      unix  -       -       n       -       -       smtp
relay     unix  -       -       n       -       -       smtp
showq     unix  n       -       n       -       -       showq
error     unix  -       -       n       -       -       error
retry     unix  -       -       n       -       -       error
discard   unix  -       -       n       -       -       discard
local     unix  -       n       n       -       -       local
virtual   unix  -       n       n       -       -       virtual
anvil     unix  -       -       n       -       1       anvil
scache    unix  -       -       n       -       1       scache
postlog   unix-dgram n  -       n       -       1       postlogd
EOC

if [ "$LOCAL_TLS" != "true" ]; then
  echo "smtpd_tls_security_level = none" >> "$CF/main.cf"
else
  if [ ! -s "$CF/tls/relay.key" ]; then
    log "generating self-signed certificate for local TLS (valid 10 years)"
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=${RELAY_HOSTNAME}" \
      -keyout "$CF/tls/relay.key" -out "$CF/tls/relay.crt" >/dev/null 2>&1
    chmod 0600 "$CF/tls/relay.key"
  fi
  cat >> "$CF/main.cf" <<EOC
smtpd_tls_cert_file = $CF/tls/relay.crt
smtpd_tls_key_file = $CF/tls/relay.key
smtpd_tls_security_level = may
smtpd_tls_loglevel = 1
EOC
  if [ "$LOCAL_TLS_LEGACY" = "true" ]; then
    log "WARNING: LOCAL_TLS_LEGACY=true allows TLS 1.0/1.1 and weak ciphers from LAN clients"
    cat >> "$CF/main.cf" <<EOC
smtpd_tls_protocols = !SSLv2, !SSLv3
smtpd_tls_mandatory_protocols = !SSLv2, !SSLv3
smtpd_tls_ciphers = low
tls_low_cipherlist = ALL:@SECLEVEL=0
tls_medium_cipherlist = ALL:@SECLEVEL=0
tls_high_cipherlist = ALL:@SECLEVEL=0
EOC
  else
    cat >> "$CF/main.cf" <<EOC
smtpd_tls_protocols = >=TLSv1.2
smtpd_tls_mandatory_protocols = >=TLSv1.2
EOC
  fi
  # port 587 (STARTTLS required) for LAN clients; port 25 stays plain/opportunistic
  cat >> "$CF/master.cf" <<EOC
587       inet  n       -       n       -       -       smtpd
  -o smtpd_tls_security_level=encrypt
EOC
  # implicit TLS on 465 as well
  cat >> "$CF/master.cf" <<EOC
465       inet  n       -       n       -       -       smtpd
  -o smtpd_tls_wrappermode=yes
  -o smtpd_tls_security_level=encrypt
EOC
fi

postfix set-permissions >/dev/null 2>&1 || true
postfix check || die "postfix check failed"

log "starting. upstream=${RELAY} tls=${TLS_LEVEL} allowed=${MYNETWORKS} size_limit=${MESSAGE_SIZE_LIMIT} local_tls=${LOCAL_TLS}"
exec postfix start-fg
