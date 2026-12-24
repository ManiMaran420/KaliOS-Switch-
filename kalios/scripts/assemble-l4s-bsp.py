#!/usr/bin/env python3
"""Pair a verified donor loader with newly built kernel/DTBs/modules/initramfs.
No donor module archive, update payload, or old initramfs is copied.
"""
from pathlib import Path
import hashlib
import re
import shutil
import subprocess
import sys
import tarfile

def sha(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

def validate_sums(p):
    subprocess.run(["sha256sum", "--strict", "-c", "SHA256SUMS"], cwd=p, check=True)

def merge_firmware(source, dest):
    """Merge actual directories; keep identical overlaps and reject conflicting entries."""
    if source.is_symlink() or not source.is_dir():
        raise ValueError(f"invalid firmware directory: {source}")
    if dest.is_symlink() or (dest.exists() and not dest.is_dir()):
        raise ValueError(f"invalid firmware destination: {dest}")
    dest.mkdir(exist_ok=True)
    for entry in sorted(source.iterdir()):
        target = dest / entry.name
        present = target.exists() or target.is_symlink()
        if entry.is_symlink():
            link = entry.readlink()
            if present:
                if not target.is_symlink() or target.readlink() != link:
                    raise ValueError(f"conflicting firmware entry: {target}")
            else:
                target.symlink_to(link)
        elif entry.is_dir():
            merge_firmware(entry, target)
        elif entry.is_file():
            if present:
                if target.is_symlink() or not target.is_file() or sha(entry) != sha(target):
                    raise ValueError(f"conflicting firmware entry: {target}")
            else:
                shutil.copy2(entry, target)
        else:
            raise ValueError(f"unsupported firmware entry: {entry}")


def assemble(donor, kernel, initrd, output):
    if output.exists():
        raise ValueError("refusing existing BSP output")
    validate_sums(donor)
    validate_sums(kernel)
    release = (kernel / "kernel-release.txt").read_text().strip()
    if not re.fullmatch(r"[0-9][A-Za-z0-9._+-]{0,127}", release):
        raise ValueError("invalid kernel release")
    config = (kernel / "kernel.config").read_text().splitlines()
    for feature in ("MMC", "MMC_BLOCK", "MMC_SDHCI", "MMC_SDHCI_TEGRA", "EXT4_FS", "DEVTMPFS", "BLK_DEV_INITRD", "RD_GZIP"):
        if f"CONFIG_{feature}=y" not in config:
            raise ValueError(f"{feature} must be built in for SD-only initramfs")
    bs = output / "bootstack"
    overlay = output / "overlay/usr/lib"
    bs.mkdir(parents=True)
    overlay.mkdir(parents=True)
    for name in ("bl31.bin", "bl33.bin", "boot.scr"):
        shutil.copy2(donor / "bootstack" / name, bs / name)
    for name in ("uImage", "nx-plat.dtimg"):
        shutil.copy2(kernel / name, bs / name)
    shutil.copy2(initrd, bs / "initramfs")
    with tarfile.open(kernel / "modules.tar.gz", "r:gz") as payload:
        payload.extractall(overlay, filter=tarfile.data_filter)
    modules = overlay / "modules"
    if {p.name for p in modules.iterdir() if p.is_dir()} != {release}:
        raise ValueError("unexpected module release(s)")
    if not (modules / release / "modules.dep").is_file():
        raise ValueError("missing exact-release module dependencies")
    firmware = donor / "overlay/usr/lib/firmware"
    if firmware.exists() or firmware.is_symlink():
        merge_firmware(firmware, overlay / "firmware")
    (output / "kernel-release.txt").write_text(release + "\n")
    (output / "source.txt").write_text(
        "KaliOS experimental L4S integration; no hardware boot attestation.\n"
        + (donor / "source.txt").read_text()
        + "\nCompiled kernel source lock:\n" + (kernel / "source-lock.tsv").read_text()
        + "\nKernel artifact SHA256SUMS:\n" + (kernel / "SHA256SUMS").read_text()
        + "\nInitramfs SHA256: " + sha(initrd) + "\n"
    )
    files = sorted(p for p in output.rglob("*") if p.is_file() and not p.is_symlink())
    (output / "SHA256SUMS").write_text("".join(f"{sha(p)}  {p.relative_to(output).as_posix()}\n" for p in files))
    subprocess.run([sys.executable, str(Path(__file__).with_name("validate-bsp.py")), str(output)], check=True)
    print(f"Assembled experimental BSP: {output}")

if __name__ == "__main__":
    try:
        if len(sys.argv) != 5:
            raise ValueError("Usage: assemble-l4s-bsp.py VERIFIED_DONOR_BSP KERNEL_ARTIFACT INITRAMFS NEW_BSP_DIR")
        assemble(*(Path(v).resolve() for v in sys.argv[1:]))
    except (ValueError, OSError, tarfile.TarError, subprocess.CalledProcessError) as e:
        print(f"Assembly stopped: {e}", file=sys.stderr)
        raise SystemExit(1)
