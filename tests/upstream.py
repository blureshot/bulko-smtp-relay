"""Fake Bulko upstream for CI: STARTTLS + AUTH, rejects unverified From domains."""
import asyncio, json, os, ssl, sys
from aiosmtpd.controller import Controller
from aiosmtpd.smtp import AuthResult, LoginPassword

USER, PASS = os.environ["UP_USER"], os.environ["UP_PASS"]
VERIFIED = os.environ.get("UP_VERIFIED_DOMAIN", "verified.test")
OUT = os.environ.get("UP_OUT", "/data/received.jsonl")


def authenticator(server, session, envelope, mechanism, auth_data):
    ok = isinstance(auth_data, LoginPassword) and auth_data.login.decode() == USER and auth_data.password.decode() == PASS
    return AuthResult(success=ok, handled=False if not ok else True)


class Handler:
    async def handle_MAIL(self, server, session, envelope, address, mail_options):
        dom = address.rsplit("@", 1)[-1].lower()
        if dom != VERIFIED:
            return f"550 5.7.1 From domain {dom} is not verified in your Bulko account. Verify it at https://bulko.io/en/sending-domains/"
        envelope.mail_from = address
        return "250 OK"

    async def handle_DATA(self, server, session, envelope):
        rec = {"auth": bool(session.authenticated), "tls": session.ssl is not None,
               "mail_from": envelope.mail_from, "rcpt": envelope.rcpt_tos,
               "data": envelope.content.decode("utf8", "replace")}
        with open(OUT, "a") as f:
            f.write(json.dumps(rec) + "\n")
        return "250 OK queued"


ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain("/certs/cert.pem", "/certs/key.pem")
c = Controller(Handler(), hostname="0.0.0.0", port=587, tls_context=ctx, require_starttls=True,
               authenticator=authenticator, auth_required=True, auth_require_tls=True)
c.start()
print("upstream ready", flush=True)
try:
    asyncio.get_event_loop().run_forever()
except KeyboardInterrupt:
    pass
