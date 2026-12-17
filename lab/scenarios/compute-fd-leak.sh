EXPECT=fd-exhaustion; TRIAGE=(--url http://127.0.0.1:8090/)
unit() { # LEAK=1 is the bad release: it never closes the template file
  cat > /tmp/fdapp.py <<'P'
import os, traceback  # traceback: loaded early so the error handler needs no new descriptor
from http.server import BaseHTTPRequestHandler, HTTPServer
held = []
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        f = open("/etc/hostname"); body = f.read().encode()
        held.append(f) if os.environ.get("LEAK") == "1" else f.close()
        self.send_response(200); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
HTTPServer(("127.0.0.1", 8090), H).serve_forever()
P
  printf '[Service]\nEnvironment=LEAK=%s\nLimitNOFILE=64\nExecStart=/usr/bin/python3 /tmp/fdapp.py\n' "$1" > /run/systemd/system/fdapp.service
  systemctl daemon-reload; systemctl restart fdapp; }
setup() { unit 0; }
break_it() { unit 1; sleep 1; for _ in $(seq 80); do curl -s -m 1 -o /dev/null http://127.0.0.1:8090/ || break; done; true; }
check() { curl -sS -m 3 http://127.0.0.1:8090/; }
evidence() { systemctl is-active fdapp; local p; p=$(systemctl show -p MainPID --value fdapp); grep 'open files' /proc/$p/limits; ls -l /proc/$p/fd | awk '{print $NF}' | sort | uniq -c | sort -rn | head -5; ss -ltn 'sport = :8090'; }
fix() { unit 0; }
cleanup() { systemctl stop fdapp; rm -f /run/systemd/system/fdapp.service; }
