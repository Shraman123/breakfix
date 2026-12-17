"""Linux host checks: filesystem blocks, inodes, deleted-but-open files, fd limits."""
import os
import re

from .core import Finding, run

FULL = 95  # percent


def parse_df(text):
    """`df -P` / `df -Pi` output -> {mount: use percent}."""
    out = {}
    for line in text.splitlines()[1:]:
        f = line.split(None, 5)
        if len(f) == 6 and f[4].endswith("%"):
            out[f[5]] = int(f[4][:-1])
    return out


def parse_nofile(limits):
    m = re.search(r"^Max open files\s+(\d+)", limits, re.M)
    return int(m.group(1)) if m else None


def deleted_open_files(dev, proc="/proc"):
    """Files on device `dev` that were removed but are still held open."""
    held = []
    for pid in filter(str.isdigit, os.listdir(proc)):
        fd_dir = f"{proc}/{pid}/fd"
        try:
            for fd in os.listdir(fd_dir):
                path = f"{fd_dir}/{fd}"
                target = os.readlink(path)
                if target.endswith(" (deleted)"):
                    st = os.stat(path)
                    if st.st_dev == dev and st.st_blocks:
                        held.append((st.st_blocks * 512, int(pid), target[:-10]))
        except OSError:
            continue  # process exited, or not ours to read
    return sorted(held, reverse=True)


def check_mount(mount):
    blocks = parse_df(run(["df", "-P", mount])[1]).get(mount)
    inodes = parse_df(run(["df", "-Pi", mount])[1]).get(mount)
    found = []
    if inodes is not None and inodes >= FULL:
        found.append(Finding(
            "inode-exhaustion", "cause", f"{mount} has no free inodes, so no new file can be created",
            f"df -i: {inodes}% inodes used; df: {blocks}% blocks used",
            "Find the directory with the most files, clear or expire them, and alert on inode use"))
    if blocks is not None and blocks >= FULL:
        held = deleted_open_files(os.stat(mount).st_dev)
        if held:
            size, pid, path = held[0]
            found.append(Finding(
                "deleted-open-file", "cause", f"{mount} is full, but its space is held by a file already deleted",
                f"pid {pid} still holds {path} ({size // 2**20} MiB, deleted); df: {blocks}%",
                "Restart or signal that process to reopen its log; fix log rotation"))
        else:
            found.append(Finding(
                "disk-full", "cause", f"{mount} is full", f"df: {blocks}% blocks used",
                "Find the largest directories with du, then free or extend the volume"))
    return found


def check_fd_limits(proc="/proc"):
    found = []
    for pid in filter(str.isdigit, os.listdir(proc)):
        try:
            used = len(os.listdir(f"{proc}/{pid}/fd"))
            with open(f"{proc}/{pid}/limits") as f:
                limit = parse_nofile(f.read())
            with open(f"{proc}/{pid}/comm") as f:
                name = f.read().strip()
        except OSError:
            continue
        if limit and used >= limit * FULL / 100:
            found.append(Finding(
                "fd-exhaustion", "cause", f"{name} (pid {pid}) has used up its open-file limit",
                f"{used} descriptors open, soft limit {limit}",
                "List /proc/PID/fd to see what is leaking; restart to restore service, then fix the leak"))
    return found
