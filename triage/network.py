"""Network checks: HTTP reachability, path MTU, TLS chain, OSPF, BGP, NAT, HAProxy."""
import ipaddress
import json
import re
import socket
from urllib.parse import urlparse

from .core import Finding, in_netns, run

PRIVATE = [ipaddress.ip_network(n) for n in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")]
CURL_EXIT = {6: "dns-failure", 7: "connection-refused", 28: "timeout", 35: "tls-handshake", 60: "tls-untrusted"}


def is_private(ip):
    return any(ipaddress.ip_address(ip) in n for n in PRIVATE)


# ---- HTTP -------------------------------------------------------------------
def check_url(url, ns=None, resolve=None, cacert=None):
    cmd = ["curl", "-sS", "-m", "6", "-o", "/dev/null", "-w", "%{http_code} %{size_download}"]
    if resolve:
        cmd += ["--resolve", resolve]
    if cacert:
        cmd += ["--cacert", cacert]
    rc, out, err = run(in_netns(ns, cmd + [url]))
    status = out.split()[0] if out.split() else "000"
    if rc == 0 and status < "500":
        return []
    code = CURL_EXIT.get(rc, "http-" + status if rc == 0 else f"curl-{rc}")
    return [Finding(code, "symptom", f"{url} fails from {ns or 'this host'}",
                    err.strip() or f"HTTP {status}", "See the cause findings")]


# ---- Path MTU ---------------------------------------------------------------
def classify_ping(rc, text):
    if rc == 0:
        return "ok"
    if re.search(r"message too long|frag needed", text, re.I):
        return "told"      # someone reported the smaller MTU: path MTU discovery works
    return "lost"


def find_mtu(probe, low=500, high=1500):
    """Largest packet size for which probe(size) is 'ok', by binary search."""
    while low < high:
        mid = (low + high + 1) // 2
        if probe(mid) == "ok":
            low = mid
        else:
            high = mid - 1
    return low


def check_path_mtu(host, ns=None):
    def probe(size):
        rc, out, err = run(in_netns(ns, ["ping", "-n", "-c1", "-W1", "-M", "do", "-s", str(size - 28), host]))
        return classify_ping(rc, out + err)

    if probe(500) != "ok" or probe(1500) != "lost":
        return []
    mtu = find_mtu(probe)
    return [Finding(
        "pmtu-blackhole", "cause", f"Packets over {mtu} bytes to {host} vanish with no ICMP error",
        f"ping -M do: {mtu} bytes answered, {mtu + 1} bytes lost silently",
        "Allow ICMP type 3 code 4 through the firewalls on the path, or clamp TCP MSS")]


# ---- TLS --------------------------------------------------------------------
def classify_tls(verify_code, certs_sent):
    if verify_code in (20, 21) and certs_sent == 1:
        return ("tls-missing-intermediate", "The server sends its own certificate but not the intermediate CA",
                "Install the full chain (leaf, then intermediate) and reload the server")
    if verify_code == 10:
        return "tls-expired", "The server certificate has expired", "Renew it and alert on days to expiry"
    if verify_code == 62:
        return ("tls-name-mismatch", "The certificate does not cover this hostname",
                "Reissue with the hostname in subjectAltName")
    return "tls-untrusted-ca", "The certificate chain does not end at a trusted root", "Check the issuing CA"


def check_tls(url, ns=None, resolve=None, cacert=None):
    u = urlparse(url)
    if u.scheme != "https":
        return []
    addr = resolve.split(":")[2] if resolve else u.hostname
    cmd = ["openssl", "s_client", "-connect", f"{addr}:{u.port or 443}", "-servername", u.hostname,
           "-verify_hostname", u.hostname, "-showcerts"]
    if cacert:
        cmd += ["-CAfile", cacert]
    _, out, _ = run(["timeout", "8", *in_netns(ns, cmd)])
    m = re.search(r"Verify return code: (\d+) \((.*?)\)", out)
    if not m or m.group(1) == "0":
        return []
    sent = out.count("BEGIN CERTIFICATE")
    code, summary, step = classify_tls(int(m.group(1)), sent)
    return [Finding(code, "cause", summary, f"openssl: code {m.group(1)} ({m.group(2)}); certificates sent: {sent}", step)]


# ---- Routing (FRR) ----------------------------------------------------------
def vtysh(router, command):
    rc, out, _ = run(["vtysh", "-N", router, "-c", command])
    try:
        return json.loads(out) if rc == 0 else {}
    except ValueError:
        return {}


def analyse_ospf(router, neighbours):
    found = []
    for rid, entries in (neighbours.get("neighbors") or {}).items():
        for n in entries if isinstance(entries, list) else [entries]:
            state = n.get("nbrState") or n.get("state") or ""
            if state.split("/")[0] in ("ExStart", "Exchange"):
                found.append(Finding(
                    "ospf-mtu-mismatch", "cause", f"{router}: OSPF neighbour {rid} is stuck before Full",
                    f"state {state} on {n.get('ifaceName', '?')}",
                    "Compare interface MTU on both ends; ExStart/Exchange almost always means they differ"))
    return found


def analyse_bgp(router, neighbours):
    found = []
    for peer, n in neighbours.items():
        if not isinstance(n, dict) or n.get("bgpState") in (None, "Established"):
            continue
        reason = n.get("lastNotificationReason", "")
        if "Bad Peer AS" in reason:
            found.append(Finding(
                "bgp-wrong-as", "cause", f"{router}: BGP peer {peer} is rejected for an AS number mismatch",
                f"state {n['bgpState']}; last notification: {reason}; {router} expects AS {n.get('remoteAs')}",
                "Confirm both AS numbers with the peer and correct remote-as"))
        else:
            found.append(Finding(
                "bgp-down", "symptom", f"{router}: BGP peer {peer} is {n['bgpState']}", reason or "no notification",
                "Check TCP 179 reachability and timers"))
    return found


def check_router(router):
    found = []
    ospf = vtysh(router, "show ip ospf neighbor json")
    if ospf:
        # Two reads: a healthy adjacency passes through Exchange for a moment.
        if analyse_ospf(router, ospf):
            run(["sleep", "3"])
            ospf = vtysh(router, "show ip ospf neighbor json")
        found += analyse_ospf(router, ospf)
    found += analyse_bgp(router, vtysh(router, "show bgp neighbors json"))
    _, flows, _ = run(in_netns(router, ["conntrack", "-L"]))
    return found + analyse_nat(router, flows)


# ---- NAT --------------------------------------------------------------------
def analyse_nat(router, conntrack):
    """Unanswered flows that leave for a public address still carrying a private source."""
    for line in conntrack.splitlines():
        if "[UNREPLIED]" not in line:
            continue
        src = re.findall(r"src=([\d.]+)", line)
        dst = re.findall(r"dst=([\d.]+)", line)
        if len(src) == 2 and len(dst) == 2 and is_private(src[0]) and not is_private(dst[0]) and dst[1] == src[0]:
            return [Finding(
                "nat-missing-snat", "cause", f"{router} forwards private addresses to the internet without source NAT",
                f"conntrack: {src[0]} -> {dst[0]} [UNREPLIED], replies would go to {dst[1]}",
                "Restore the SNAT/MASQUERADE rule for the outside interface")]
    return []


# ---- HAProxy ----------------------------------------------------------------
def analyse_haproxy(csv):
    rows = [line.split(",") for line in csv.lstrip("# ").splitlines() if line]
    if not rows:
        return []
    col = {name: i for i, name in enumerate(rows[0])}
    servers = {}
    for r in rows[1:]:
        if r[col["svname"]] not in ("FRONTEND", "BACKEND"):
            servers.setdefault(r[col["pxname"]], []).append(r)
    found = []
    for backend, rs in servers.items():
        if all(r[col["status"]].startswith("DOWN") for r in rs):
            checks = {f"{r[col['check_status']]}/{r[col['check_code']]}" for r in rs}
            app_alive = all(c.startswith("L7STS") for c in checks)
            found.append(Finding(
                "lb-health-check-mismatch" if app_alive else "lb-backends-down", "cause",
                f"Load balancer marked every server in '{backend}' down"
                + (", yet they answer HTTP: the health check itself is wrong" if app_alive else ""),
                "health check result: " + ", ".join(sorted(checks)),
                "Request the health path by hand and correct it" if app_alive else "Check the backend service"))
    return found


def check_haproxy(sock):
    try:
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(5)
            s.connect(sock)
            s.sendall(b"show stat\n")
            data = b""
            while chunk := s.recv(65536):
                data += chunk
    except OSError:
        return []
    return analyse_haproxy(data.decode())
