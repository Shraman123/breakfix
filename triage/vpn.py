"""IPsec (strongSwan in a container) checks."""
import re

from .core import Finding, run


def analyse_ipsec(name, status, log):
    if "ESTABLISHED" in status and "INSTALLED" in status:
        return []
    if "NO_PROPOSAL_CHOSEN" in log or "no proposal found" in log:
        got = re.findall(r"received proposals: (.+)", log)
        want = re.findall(r"configured proposals: (.+)", log)
        detail = f"; received {got[-1]}; configured {want[-1]}" if got and want else ""
        return [Finding("ipsec-proposal-mismatch", "cause", f"{name}: the peers share no IKE/ESP cipher proposal",
                        "log: NO_PROPOSAL_CHOSEN" + detail, "Set the same encryption, integrity and DH group on both ends")]
    if "AUTHENTICATION_FAILED" in log or "MAC mismatched" in log:
        return [Finding("ipsec-auth-failed", "cause", f"{name}: IKE authentication failed", "log: AUTHENTICATION_FAILED",
                        "Compare the pre-shared key and peer identities")]
    return [Finding("ipsec-down", "symptom", f"{name}: no IPsec tunnel is up", "no ESTABLISHED SA", "Check UDP 500/4500")]


def check_vpn(container):
    _, started, _ = run(["docker", "inspect", "-f", "{{.State.StartedAt}}", container])
    _, status, _ = run(["docker", "exec", container, "ipsec", "statusall"])
    _, out, err = run(["docker", "logs", "--since", started.strip(), container])
    return analyse_ipsec(container, status, out + err)
