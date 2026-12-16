#!/usr/bin/env python3
"""Materialize only documented Switchroot bootstack and kernel/firmware assets.
Fails closed when upstream layout varies; never installs Ubuntu packages.
"""
from pathlib import Path
import hashlib
import shutil
import sys
import re
import subprocess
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
    # The package inventory obtained in CI identifies these two different
    # paths: boot files in opt/switchroot/bootstack and modules.tar.gz next to it.
    for name in ("modules.tar.gz", "update.tar.gz"):
        p = directory / name
        if p.is_file() and not p.is_symlink():
            shutil.copy2(p, bs / name)
    archive_path = boot / "opt/switchroot/modules.tar.gz"
    if not archive_path.is_file():
        archive_path = directory / "modules.tar.gz"
    overlay = out / "overlay"
    overlay.mkdir()
    decoded = out.parent / (out.name + "-decoded-modules")
    candidate_roots = [boot]
    if archive_path.is_file() and not archive_path.is_symlink():
        decoded.mkdir()
        # A module archive may contain donor build/source symlinks. Skip only
        # those links; tarfile's data filter rejects all other unsafe entries.
        def module_filter(member, destination):
            if member.issym() and Path(member.name).name in ("build", "source"):
                return None
            return tarfile.data_filter(member, destination)
        with tarfile.open(archive_path, "r:*") as archive:
            print("Module archive members (first 25):", flush=True)
            for member in archive.getmembers()[:25]:
                print(member.name, flush=True)
            archive.extractall(decoded, filter=module_filter)
        candidate_roots.append(decoded)
    # Derive the exact kernel release from donor header directory and/or actual
    # module release directory. modules.dep is sometimes created by depmod
    # during installation and isn't required to be bundled by the publisher.
    release_re = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+[A-Za-z0-9._+-]*$")
    header_releases = {
        p.name.removeprefix("linux-headers-")
        for p in (boot / "usr/src").glob("linux-headers-*")
        if p.is_dir() and release_re.fullmatch(p.name.removeprefix("linux-headers-"))
    }
    modules = []
    for root in candidate_roots:
        for folder in root.rglob("*"):
            if not folder.is_dir() or folder.is_symlink() or not release_re.fullmatch(folder.name):
                continue
            if folder.parent.name != "modules" and root != decoded:
                continue
            if (folder / "modules.dep").is_file() or any(
                p.is_file() for p in folder.rglob("*.ko*")
            ):
                modules.append(folder)
    if not modules:
        raise ValueError("No versioned kernel module directory. Review the upstream package inventory and use manual BSP contract.")
    releases = {p.name for p in modules}
    if len(releases) != 1:
        raise ValueError(f"ambiguous kernel releases: {releases}")
    release = releases.pop()
    if header_releases and release not in header_releases:
        raise ValueError(f"kernel headers {header_releases} do not match modules {release}")
    mods = sorted(modules)[0]
    for duplicate in modules:
        if duplicate == mods:
            continue
        if (duplicate / "modules.dep").is_file() and (mods / "modules.dep").is_file():
            if (duplicate / "modules.dep").read_bytes() != (mods / "modules.dep").read_bytes():
                raise ValueError("conflicting modules.dep for same release")
        else:
            raise ValueError("multiple module trees without matching dependency manifests")
    mod_dest = overlay / "usr/lib/modules" / release
    copy_tree(mods, mod_dest)
    for name in ("build", "source"):
        p = mod_dest / name
        if p.is_symlink():
            p.unlink()
    if not (mod_dest / "modules.dep").is_file():
        # depmod expects /lib/modules; keep a temporary merged-/usr alias
        # only while generating metadata, then remove it from the overlay.
        alias = overlay / "lib"
        alias.symlink_to("usr/lib", target_is_directory=True)
        try:
            subprocess.run(["depmod", "-b", str(overlay), release], check=True)
        finally:
            alias.unlink()
    if not (mod_dest / "modules.dep").is_file():
        raise ValueError("dependency generation did not produce modules.dep")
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
    except (ValueError, OSError, tarfile.TarError, subprocess.CalledProcessError) as exc:
        print(f"BSP preparation stopped: {exc}", file=sys.stderr)
        raise SystemExit(1)
