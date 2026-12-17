"""Kubernetes namespace checks, from `kubectl get -o json` only."""
import json

from .core import Finding, run


def matches(selector, labels):
    return bool(selector) and all(labels.get(k) == v for k, v in selector.items())


def analyse_services(services, pods):
    found = []
    for s in services:
        sel = s["spec"].get("selector")
        if sel and not any(matches(sel, p["metadata"].get("labels", {})) for p in pods):
            have = sorted({f"{k}={v}" for p in pods for k, v in p["metadata"].get("labels", {}).items()
                           if k != "pod-template-hash"})
            found.append(Finding(
                "service-selector-mismatch", "cause", f"Service {s['metadata']['name']} selects no pods",
                f"selector {sel}; pod labels present: {', '.join(have) or 'none'}",
                "Make the Service selector match the pod labels, then confirm endpoints appear"))
    return found


def analyse_pods(pods):
    found = []
    for p in pods:
        for c in p.get("status", {}).get("containerStatuses", []):
            for st in (c.get("state", {}), c.get("lastState", {})):
                t = st.get("terminated") or {}
                if t.get("reason") == "OOMKilled" and not c.get("ready"):
                    spec = next(x for x in p["spec"]["containers"] if x["name"] == c["name"])
                    limit = spec.get("resources", {}).get("limits", {}).get("memory", "none")
                    found.append(Finding(
                        "oom-killed", "cause", f"Pod {p['metadata']['name']} is killed for exceeding its memory limit",
                        f"OOMKilled, exit {t.get('exitCode')}, restarts {c.get('restartCount')}, limit {limit}",
                        "Compare real memory use with the limit; fix the growth or raise the limit"))
                    break
            why = (c.get("state", {}).get("waiting") or {}).get("reason")
            if why in ("ImagePullBackOff", "ErrImagePull"):
                found.append(Finding("image-pull", "cause", f"Pod {p['metadata']['name']} cannot pull its image",
                                     f"{why}: {c.get('image')}", "Check the tag, registry and pull secret"))
    return found


def allows_dns(policy):
    for rule in policy["spec"].get("egress") or []:
        ports = rule.get("ports")
        if not ports or any(str(p.get("port")) == "53" for p in ports):
            return True
    return False


def analyse_policies(policies, pods):
    """Pods isolated for egress where no policy selecting them allows port 53."""
    found, seen = [], set()
    for p in pods:
        labels = p["metadata"].get("labels", {})
        mine = [n for n in policies if "Egress" in n["spec"].get("policyTypes", [])
                and (not n["spec"].get("podSelector", {}).get("matchLabels")
                     or matches(n["spec"]["podSelector"]["matchLabels"], labels))]
        names = ", ".join(n["metadata"]["name"] for n in mine)
        if mine and names not in seen and not any(map(allows_dns, mine)):
            seen.add(names)
            found.append(Finding(
                "netpol-blocks-dns", "cause", f"NetworkPolicy {names} blocks DNS for pod {p['metadata']['name']}",
                "egress is restricted and no rule allows port 53", "Allow UDP and TCP 53 to kube-dns"))
    return found


def check_namespace(ns):
    def get(kind):
        rc, out, _ = run(["kubectl", "-n", ns, "get", kind, "-o", "json"])
        return json.loads(out)["items"] if rc == 0 else []

    pods = get("pods")
    return analyse_services(get("services"), pods) + analyse_pods(pods) + analyse_policies(get("networkpolicies"), pods)
