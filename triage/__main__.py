import argparse
import json
from urllib.parse import urlparse

from . import host, kube, network, vpn


def main():
    p = argparse.ArgumentParser(prog="triage", description=__doc__ or "Read-only first-look diagnostics")
    p.add_argument("--mount", action="append", default=[], help="filesystem to check (default /)")
    p.add_argument("--url", help="URL the customer says is failing")
    p.add_argument("--netns", help="network namespace to test from")
    p.add_argument("--resolve", help="curl-style host:port:address")
    p.add_argument("--cacert", help="CA bundle to trust")
    p.add_argument("--router", action="append", default=[], help="FRR router / namespace to inspect")
    p.add_argument("--haproxy", help="HAProxy admin socket")
    p.add_argument("--vpn", action="append", default=[], help="strongSwan container")
    p.add_argument("--k8s", help="Kubernetes namespace")
    p.add_argument("--json", action="store_true")
    a = p.parse_args()

    found = host.check_fd_limits()
    for m in a.mount or ["/"]:
        found += host.check_mount(m)
    if a.url:
        found += network.check_url(a.url, a.netns, a.resolve, a.cacert)
        found += network.check_tls(a.url, a.netns, a.resolve, a.cacert)
        if a.netns:
            found += network.check_path_mtu(urlparse(a.url).hostname, a.netns)
    for r in a.router:
        found += network.check_router(r)
    if a.haproxy:
        found += network.check_haproxy(a.haproxy)
    for c in a.vpn:
        found += vpn.check_vpn(c)
    if a.k8s:
        found += kube.check_namespace(a.k8s)

    found.sort(key=lambda f: f.level != "cause")
    if a.json:
        print(json.dumps([f.dict() for f in found], indent=2))
    elif not found:
        print("No known fault found.")
    else:
        for f in found:
            print(f"[{f.level.upper()}] {f.code}: {f.summary}\n  evidence: {f.evidence}\n  next:     {f.next_step}")


main()
