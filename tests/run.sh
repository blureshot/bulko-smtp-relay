#!/usr/bin/env bash
# Integration tests: image + fake upstream SMTP (STARTTLS+AUTH) on a throwaway docker network.
set -euo pipefail
IMAGE="${IMAGE:-bulko-smtp-relay:test}"
HERE="$(cd "$(dirname "$0")" && pwd)"
NET=bsr-test-net; W="$(mktemp -d)"
UP=bsr-upstream; R=bsr-relay
pass=0; fail=0
ok()  { echo "PASS: $1"; pass=$((pass+1)); }
bad() { echo "FAIL: $1"; fail=$((fail+1)); }
cleanup() { [ -n "${KEEP:-}" ] && cat "$W/data/received.jsonl" >&2; docker rm -f $UP $R >/dev/null 2>&1 || true; docker network rm $NET >/dev/null 2>&1 || true; rm -rf "$W"; }
trap cleanup EXIT
cleanup_c() { docker rm -f $R >/dev/null 2>&1 || true; }

docker network create --subnet 172.31.77.0/24 $NET >/dev/null
mkdir -p "$W/certs" "$W/data"; chmod 777 "$W/data"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=upstream" -keyout "$W/certs/key.pem" -out "$W/certs/cert.pem" >/dev/null 2>&1
docker run -d --name $UP --network $NET -v "$W/certs:/certs:ro" -v "$W/data:/data" -v "$HERE/upstream.py:/upstream.py:ro" \
  -e UP_USER=relayuser -e UP_PASS=s3cret python:3.12-alpine sh -c "pip install -q aiosmtpd && python /upstream.py" >/dev/null
for i in $(seq 60); do docker logs $UP 2>&1 | grep -q "upstream ready" && break; sleep 1; done
docker logs $UP 2>&1 | grep -q "upstream ready" || { docker logs $UP; echo "upstream did not start"; exit 1; }

start_relay() { # extra docker args...
  cleanup_c
  docker run -d --name $R --network $NET "$@" "$IMAGE" >/dev/null
  for i in $(seq 40); do [ "$(docker inspect -f '{{.State.Health.Status}}' $R)" = healthy ] && return 0; sleep 1; done
  docker logs $R; return 1
}
send() { # host port from to
  python3 "$HERE/send.py" "$@"
}
BASE=(-e BULKO_SMTP_HOST=$UP -e BULKO_SMTP_USER=relayuser -e BULKO_SMTP_PASS=s3cret -e BULKO_TLS_VERIFY=false)
RIP() { docker inspect -f '{{(index .NetworkSettings.Networks "'$NET'").IPAddress}}' $R; }

# 1. startup refusals
for v in "" "0.0.0.0/0" "::/0" "0.0.0.0/0,10.0.0.0/8"; do
  if docker run --rm --network $NET "${BASE[@]}" -e ALLOWED_NETWORKS="$v" "$IMAGE" >/dev/null 2>&1; then bad "startup refused for ALLOWED_NETWORKS='$v'"; else ok "startup refused for ALLOWED_NETWORKS='$v'"; fi
done
if docker run --rm "${BASE[@]}" -e ALLOWED_NETWORKS=10.0.0.0/8 -e BULKO_SMTP_PASS= "$IMAGE" >/dev/null 2>&1; then bad "startup refused without password"; else ok "startup refused without password"; fi

# 2. allowed network: relayed with AUTH over TLS
start_relay "${BASE[@]}" -e ALLOWED_NETWORKS=172.31.77.0/24 -e FROM_REWRITE=scanner@verified.test
: > "$W/data/received.jsonl"
if send "$(RIP)" 25 printer@lan.example user@example.com "hello from printer"; then ok "allowed client accepted"; else bad "allowed client accepted"; fi
sleep 4
python3 - "$W/data/received.jsonl" <<'PY' && ok "relayed with AUTH over TLS, From rewritten (envelope and header)" || bad "relayed with AUTH over TLS, From rewritten"
import json,sys
recs=[json.loads(l) for l in open(sys.argv[1])]
assert len(recs)==1, recs
r=recs[0]
assert r["auth"] and r["tls"], r
assert r["mail_from"]=="scanner@verified.test", r["mail_from"]
assert "From: " in r["data"] and "scanner@verified.test" in r["data"].split("\n\n")[0], r["data"][:300]
assert "printer@lan.example" not in r["data"].split("\n\n")[0], r["data"][:300]
assert r["rcpt"]==["user@example.com"]
PY

# 3. disallowed network
start_relay "${BASE[@]}" -e ALLOWED_NETWORKS=10.99.0.0/24
: > "$W/data/received.jsonl"
if send "$(RIP)" 25 a@verified.test user@example.com "should not pass" 2>"$W/err"; then bad "disallowed client rejected"; else ok "disallowed client rejected ($(tr -d '\n' <"$W/err" | cut -c1-80))"; fi
sleep 2; [ ! -s "$W/data/received.jsonl" ] && ok "nothing relayed for disallowed client" || bad "nothing relayed for disallowed client"

# 4. unverified From without FROM_REWRITE: upstream rejection shows in logs
start_relay "${BASE[@]}" -e ALLOWED_NETWORKS=172.31.77.0/24
send "$(RIP)" 25 printer@lan.example user@example.com "x" || true
sleep 5
docker logs $R 2>&1 | grep -q "is not verified in your Bulko account" && ok "upstream 550 5.7.1 visible in container logs" || bad "upstream 550 5.7.1 visible in container logs"

# 5. wrong password
start_relay -e BULKO_SMTP_HOST=$UP -e BULKO_SMTP_USER=relayuser -e BULKO_SMTP_PASS=wrong -e BULKO_TLS_VERIFY=false -e ALLOWED_NETWORKS=172.31.77.0/24 -e FROM_REWRITE=scanner@verified.test
send "$(RIP)" 25 p@lan.example user@example.com "x" || true
sleep 6
docker logs $R 2>&1 | grep -qi "authentication failed\|535" && ok "auth failure visible in logs" || bad "auth failure visible in logs"

# 6. secrets via _FILE + local TLS on 587
echo -n relayuser > "$W/u"; echo -n s3cret > "$W/p"; chmod 644 "$W/u" "$W/p"
start_relay -v "$W/u:/run/secrets/u:ro" -v "$W/p:/run/secrets/p:ro" -e BULKO_SMTP_USER_FILE=/run/secrets/u -e BULKO_SMTP_PASS_FILE=/run/secrets/p \
  -e BULKO_SMTP_HOST=$UP -e BULKO_TLS_VERIFY=false -e ALLOWED_NETWORKS=172.31.77.0/24 -e FROM_REWRITE=scanner@verified.test -e LOCAL_TLS=true
: > "$W/data/received.jsonl"
if send "$(RIP)" 587 p@lan.example user@example.com "via local starttls" --starttls; then ok "local STARTTLS on 587 accepted (secrets from files)"; else bad "local STARTTLS on 587"; fi
sleep 4; [ "$(wc -l < "$W/data/received.jsonl")" = 1 ] && ok "mail from 587 relayed upstream" || bad "mail from 587 relayed upstream"

echo; echo "passed=$pass failed=$fail"
[ "$fail" = 0 ]
