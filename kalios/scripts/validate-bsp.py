#!/usr/bin/env python3
"""Reject overlay entries outside the allowed kernel/firmware/boot layout."""
from pathlib import Path
import sys

allowed = ("boot", "usr/lib/modules", "usr/lib/firmware",
           "lib/modules", "lib/firmware")
parents = {"usr", "usr/lib", "lib"}

def validate(bsp: Path) -> None:
    overlay = bsp / "overlay"
    for base in (overlay, bsp / "bootstack"):
        if not base.is_dir() or base.is_symlink():
            raise ValueError(f"invalid directory: {base}")
        for path in base.rglob("*"):
            rel = path.relative_to(base).as_posix()
            if base == overlay:
                inside = any(rel == a or rel.startswith(a + "/") for a in allowed)
                if not inside and not (rel in parents and path.is_dir() and not path.is_symlink()):
                    raise ValueError(f"unexpected BSP overlay path: {rel}")
                if path.is_symlink():
                    if rel in allowed or rel in parents:
                        raise ValueError(f"invalid top-level symlink: {rel}")
                    target = path.resolve(strict=False)
                    if not target.is_relative_to(base.resolve()):
                        raise ValueError(f"symlink escapes overlay: {rel}")
            elif path.is_symlink():
                raise ValueError(f"FAT32 bootstack may not contain symlinks: {rel}")
            if not (path.is_symlink() or path.is_dir() or path.is_file()):
                raise ValueError(f"special filesystem entry: {rel}")

if __name__ == "__main__":
    try:
        validate(Path(sys.argv[1]).resolve())
    except (ValueError, OSError, IndexError) as exc:
        print(exc, file=sys.stderr)
        raise SystemExit(1)
