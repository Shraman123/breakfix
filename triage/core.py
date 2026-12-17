import subprocess
from dataclasses import dataclass, asdict


@dataclass
class Finding:
    code: str          # stable id, e.g. "inode-exhaustion"
    level: str         # "cause" = explains the outage, "symptom" = what the user sees
    summary: str
    evidence: str
    next_step: str

    def dict(self):
        return asdict(self)


def run(cmd, timeout=15):
    """Run a command, never raise. Returns (exit code, stdout, stderr)."""
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, errors="replace")
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        return 124, "", "timed out"
    except FileNotFoundError:
        return 127, "", f"{cmd[0]}: not installed"


def in_netns(ns, cmd):
    return ["ip", "netns", "exec", ns, *cmd] if ns else cmd
