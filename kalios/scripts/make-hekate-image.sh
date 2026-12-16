#!/usr/bin/env bash
# Build a split ext4 *file* for Hekate installation on a dedicated test microSD.
# No block devices, loop devices, partition edits, or eMMC flashing.
set -Eeuo pipefail
(( EUID == 0 )) || { echo 'Run with sudo to preserve rootfs metadata.' >&2; exit 1; }
(( $# == 1 )) || { echo "Usage: sudo $0 PACKED_EXPERIMENTAL_ARTIFACT_DIR" >&2; exit 2; }
input="$(realpath -e -- "$1")"
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
(cd "$input" && sha256sum --strict -c SHA256SUMS)
for x in mkfs.ext4 e2fsck 7z split; do command -v "$x" >/dev/null || { echo "Missing: $x" >&2; exit 1; }; done
mkdir -p "$repo/work" "$repo/dist"
temp="$(mktemp -d "$repo/work/hekate.XXXXXXXX")"
mkdir -p "$temp/root" "$temp/sd/switchroot/install"
tar --numeric-owner --xattrs --acls -xJf "$input/rootfs.tar.xz" -C "$temp/root"
tar -xzf "$input/sd-files.tar.gz" -C "$temp/sd"
# Modern ext4 features added after the L4T 4.9-era kernel are explicitly omitted.
# The resulting filesystem is still only a candidate, not hardware-certified.
bytes="$(du -sb "$temp/root" | cut -f1)"
chunk=4194304
size="$(( (bytes + bytes / 3 + 1073741824 + chunk - 1) / chunk * chunk ))"
if (( size < 4294967296 )); then size=4294967296; fi
image="$temp/l4t.ext4.img"
truncate -s "$size" "$image"
mkfs.ext4 -F -b 4096 -L SWR-KALI -O ^orphan_file,^metadata_csum_seed -d "$temp/root" "$image"
# Read-only verification. Never run against a physical device.
e2fsck -fn "$image"
split -b 4290772992 -d -a 2 "$image" "$temp/sd/switchroot/install/l4t."
out="$(mktemp -d "$repo/dist/kalios-hekate-EXPERIMENTAL.XXXXXXXX")"
(cd "$temp/sd" && 7z a -t7z "$out/kalios-switch-EXPERIMENTAL.7z" .)
cp "$input/bsp-source.txt" "$out/"
printf 'Unverified hardware build. Dedicated blank test microSD only.\nImage bytes: %s\nPartition label: SWR-KALI\n' "$size" > "$out/INSTALL-WARNING.txt"
(cd "$out" && sha256sum kalios-switch-EXPERIMENTAL.7z bsp-source.txt INSTALL-WARNING.txt > SHA256SUMS)
# The caller must be able to read the completed artifact after sudo exits.
chmod 755 "$out"
chmod 644 "$out"/{kalios-switch-EXPERIMENTAL.7z,bsp-source.txt,INSTALL-WARNING.txt,SHA256SUMS}
echo "$out"
