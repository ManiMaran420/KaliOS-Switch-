#!/usr/bin/env python3
"""Materialize only documented Switchroot bootstack and kernel/firmware assets.
Fails closed when upstream layout varies; never installs Ubuntu packages.
"""
from pathlib import Path
import hashlib
import shutil
import sys
import tarfile

REQUIRED = ("bl31.bin", "bl33.bin", "boot.scr", "uImage", "nx-plat.dtimg", "initramfs")
BOOT_PKG = "switch-bsp"
FW_PKG = "nvidia-l4t-firmware"

def checksum(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

def one(candidates, label):
    matches = sorted(set(p for p in candidates if p.is_file()))
    if len(matches) != 1:
        raise ValueError(f"{label}: expected exactly one matching asset, got {matches}")
    return matches[0]

def copy_tree(src, dst):
    shutil.copytree(src, dst, dirs_exist_ok=True, symlinks=True)

def prepare(inputs: Path, out: Path, lock: Path):
    if out.exists():
        raise ValueError(f"refusing existing output: {out}")
    # Recheck locked package provenance before deriving the BSP.
    for row in lock.read_text().splitlines():
        if not row or row.startswith("#"):
            continue
        name, _, sha, _ = row.split("\t")
        if checksum(inputs / "debs" / f"{name}.deb") != sha:
            raise ValueError(f"checksum mismatch for {name}")
    boot = inputs / "extracted" / BOOT_PKG
    fw = inputs / "extracted" / FW_PKG
    # Upstream apply.sh/create_image.sh copies /opt/switchroot/bootstack.
    directory = boot / "opt/switchroot/bootstack"
    if not directory.is_dir():
        raise ValueError("Upstream package does not expose /opt/switchroot/bootstack; inspect inventory")
    for name in REQUIRED:
        candidate = directory / name
        if not candidate.is_file() or candidate.is_symlink() or candidate.stat().st_size == 0:
            raise ValueError(f"missing documented bootstack file: {name}")
    out.mkdir(parents=True)
    bs = out / "bootstack"
    bs.mkdir()
    # Copy required binaries only; no Ubuntu icon/config or install scripts.
    for name in REQUIRED:
        shutil.copy2(directory / name, bs / name)
    # Retain donor archives used for its module/firmware bootstrap, if present.
    for name in ("modules.tar.gz", "update.tar.gz"):
        p = directory / name
        if p.is_file() and not p.is_symlink():
            shutil.copy2(p, bs / name)
    overlay = out / "overlay"
    overlay.mkdir()
    # Extract the module archive into a private work directory if required;
    # data filter rejects absolute paths, special files and escaping symlinks.
    decoded = out.parent / (out.name + "-decoded-modules")
    candidate_roots = [boot]
    if (bs / "modules.tar.gz").is_file():
        decoded.mkdir()
        with tarfile.open(bs / "modules.tar.gz", "r:*") as archive:
            archive.extractall(decoded, filter="data")
        candidate_roots.append(decoded)
    modules = []
    for root in candidate_roots:
        for dep in root.rglob("modules.dep"):
            if dep.is_file() and not dep.is_symlink() and (dep.parent.parent.name == "modules" or root == decoded):
                modules.append(dep.parent)
    if not modules:
        raise ValueError("No matching module directory with modules.dep. Review the upstream package inventory and use manual BSP contract.")
    releases = {p.name for p in modules}
    if len(releases) != 1:
        raise ValueError(f"ambiguous kernel releases: {releases}")
    release = releases.pop()
    # Choose the donor module directory, reject inconsistent duplicates.
    mods = sorted(modules)[0]
    for duplicate in modules:
        if duplicate == mods:
            continue
        if (duplicate / "modules.dep").read_bytes() != (mods / "modules.dep").read_bytes():
            raise ValueError("conflicting modules.dep for same release")
    mod_dest = overlay / "usr/lib/modules" / release
    copy_tree(mods, mod_dest)
    for name in ("build", "source"):
        p = mod_dest / name
        if p.is_symlink():
            p.unlink()
    for root in [fw, boot, decoded]:
        for rel in ("lib/firmware", "usr/lib/firmware"):
            src = root / rel
            if src.is_dir():
                copy_tree(src, overlay / "usr/lib/firmware")
    (out / "kernel-release.txt").write_text(release + "\n")
    (out / "source.txt").write_text(
        "Source: https://theofficialgman.github.io/l4t-debs/\n"
        "Ubuntu Noble component, pinned inputs (data extraction only):\n" + lock.read_text()
        + "\nKernel release derived from modules.dep: " + release + "\n"
        + "Experimental: donor initramfs, kernel and userspace compatibility must be hardware-tested.\n"
    )
    # validate-bsp.py performs a second, strict topology check before packaging.
    files = sorted(p for p in out.rglob("*") if p.is_file() and not p.is_symlink())
    (out / "SHA256SUMS").write_text("".join(f"{checksum(p)}  {p.relative_to(out).as_posix()}\n" for p in files))
    print(f"Candidate BSP: {out} (kernel release {release})")

if __name__ == "__main__":
    try:
        if len(sys.argv) != 3:
            raise ValueError("Usage: prepare-upstream-bsp.py DOWNLOADED_BSP_OUTPUT NEW_BSP_DIRECTORY")
        prepare(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve(),
                Path(__file__).resolve().parents[1] / "config/bsp-lock.tsv")
    except (ValueError, OSError, tarfile.TarError) as exc:
        print(f"BSP preparation stopped: {exc}", file=sys.stderr)
        raise SystemExit(1)
