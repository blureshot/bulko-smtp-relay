import smtplib, ssl, sys
from email.message import EmailMessage
host, port, frm, to, body = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5]
m = EmailMessage(); m["From"] = f"Printer <{frm}>"; m["To"] = to; m["Subject"] = "Scan"; m.set_content(body)
s = smtplib.SMTP(host, port, timeout=20)
if "--starttls" in sys.argv:
    c = ssl.create_default_context(); c.check_hostname = False; c.verify_mode = ssl.CERT_NONE
    s.starttls(context=c)
s.send_message(m); s.quit()
