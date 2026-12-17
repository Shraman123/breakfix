EXPECT=lb-health-check-mismatch; TRIAGE=(--url http://127.0.0.1:8080/ --haproxy /tmp/haproxy.sock)
touch /tmp/lbapp.pids
app() { # $1 = path on which this release serves its health page
  xargs -r kill < /tmp/lbapp.pids 2>/dev/null; rm -f /tmp/lbapp.pids; sleep 1
  cat > /tmp/lbapp.py <<'P'
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        ok = self.path in ("/", sys.argv[2])
        self.send_response(200 if ok else 404); self.send_header("Content-Length", "3"); self.end_headers(); self.wfile.write(b"ok\n" if ok else b"no\n")
    def log_message(self, *a): pass
HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
P
  for p in 8081 8082; do python3 /tmp/lbapp.py $p "$1" & echo $! >> /tmp/lbapp.pids; done; }
lb() {
  cat > /tmp/haproxy.cfg <<C
global
  stats socket /tmp/haproxy.sock level admin
defaults
  mode http
  timeout connect 2s
  timeout client 5s
  timeout server 5s
frontend www
  bind 127.0.0.1:8080
  default_backend app
backend app
  option httpchk GET $1
  server app1 127.0.0.1:8081 check inter 500ms
  server app2 127.0.0.1:8082 check inter 500ms
C
  [ -f /tmp/haproxy.pid ] && kill "$(cat /tmp/haproxy.pid)"; sleep 1; haproxy -D -f /tmp/haproxy.cfg -p /tmp/haproxy.pid; }
setup() { app /healthz; lb /healthz; }
break_it() { app /health; sleep 3; }      # new release renamed the endpoint
check() { curl -sS -f -m 3 http://127.0.0.1:8080/; }
evidence() { echo 'show stat' | socat - UNIX:/tmp/haproxy.sock | cut -d, -f1,2,18,37,38; for p in /healthz /health /; do echo "direct $p: $(curl -s -o /dev/null -w '%{http_code}' 127.0.0.1:8081$p)"; done; }
fix() { lb /health; }
cleanup() { xargs -r kill < /tmp/lbapp.pids; kill "$(cat /tmp/haproxy.pid)"; rm -f /tmp/haproxy.pid /tmp/lbapp.pids; }
