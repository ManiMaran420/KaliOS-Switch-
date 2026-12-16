#!/usr/bin/env python3
"""Gate legacy kernel packaging; a version check is not hardware validation."""
from pathlib import Path
import re
import sys
import os

def baseline(kernel: str, package_manifest: Path):
    m = re.match(r"^(\d+)\.(\d+)\.(\d+)", kernel)
    if not m:
        raise ValueError(f"unrecognized kernel release: {kernel}")
    kv = tuple(map(int, m.groups()))
    systemd = None
    for line in package_manifest.read_text().splitlines():
        p = line.split("\t")
        if len(p) >= 2 and p[0] == "systemd":
            version = p[1].split(":")[-1]
            v = re.match(r"^(\d+)", version)
            if not v:
                raise ValueError(f"unrecognized systemd version: {p[1]}")
            systemd = int(v.group(1))
            break
    if systemd is None:
        raise ValueError("systemd package not present in the userspace manifest")
    # Conservative guard: systemd >=258 removed cgroup v1 support and recent
    # upstream systemd documents a 5.10 minimum. Backported vendor kernels
    # can work only after checking actual kernel facilities and boot logs.
    requires_review = systemd >= 258 and kv < (5, 10, 0)
    return systemd, requires_review

if __name__ == "__main__":
    try:
        version, review = baseline(sys.argv[1], Path(sys.argv[2]))
        print(f"Kernel {sys.argv[1]}, systemd major {version}")
        if review:
            print("LEGACY KERNEL: review cgroup v2, clone3, pidfd, modern mount API and other systemd requirements; boot is not established.", file=sys.stderr)
            if os.environ.get("KALIOS_ACK_LEGACY_KERNEL") != "1":
                print("Stopped. Use a reviewed backported kernel, or acknowledge experimental lab-only packaging with KALIOS_ACK_LEGACY_KERNEL=1.", file=sys.stderr)
                raise SystemExit(2)
    except (ValueError, OSError, IndexError) as exc:
        print(exc, file=sys.stderr)
        raise SystemExit(1)
