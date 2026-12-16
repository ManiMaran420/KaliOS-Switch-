#!/usr/bin/env bash
# Package a user-supplied, reviewed Switchroot bootstack and BSP overlay.
# No physical devices touched. No firmware is fetched or redistributed here.
set -Eeuo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
if (( $# != 2 )); then echo "Usage: sudo $0 ROOTFS_ARTIFACT_DIR BSP_DIR" >&2; exit 2; fi
(( EUID == 0 )) || { echo 'Root required to preserve numeric owners and extended attributes.' >&2; exit 1; }
rootfs_artifact="$(realpath -e -- "$1")"
bsp="$(realpath -e -- "$2")"
for f in rootfs.tar.xz SHA256SUMS packages.tsv build-info.txt; do test -f "$rootfs_artifact/$f"; done
(cd "$rootfs_artifact" && sha256sum --strict -c SHA256SUMS)
test -d "$bsp/bootstack"
test -d "$bsp/overlay"
test -f "$bsp/kernel-release.txt"
test -f "$bsp/source.txt"
test -f "$bsp/SHA256SUMS"
python3 "$repo/scripts/validate-bsp.py" "$bsp"
# The checksum file must cover all regular input files (except itself).
(
  cd "$bsp"
  # Ignore ordering, but reject missing or unexpected entries.
  diff -u <( { find bootstack overlay -type f -print; printf '%s\n' kernel-release.txt source.txt; } | sort) <(sed -E 's/^[0-9a-f]{64} [ *]//' SHA256SUMS | sort)
  sha256sum --strict -c SHA256SUMS
)
release="$(cat "$bsp/kernel-release.txt")"
python3 "$repo/scripts/check-kernel-compat.py" "$release" "$rootfs_artifact/packages.tsv"
[[ "$release" =~ ^[0-9][A-Za-z0-9._+-]{0,127}$ ]] || { echo 'Invalid kernel release' >&2; exit 1; }
if [[ ! -f "$bsp/overlay/usr/lib/modules/$release/modules.dep" && ! -f "$bsp/overlay/lib/modules/$release/modules.dep" ]]; then
  echo 'Missing modules.dep for the exact kernel release.' >&2; exit 1
fi
find "$bsp/bootstack" -mindepth 1 -type f -print -quit | grep -q . || { echo 'Empty bootstack' >&2; exit 1; }
# FAT32 cannot represent Unix symlinks.
if find "$bsp/bootstack" -type l -print -quit | grep -q .; then echo 'Bootstack has symlinks; prepare actual files for FAT32.' >&2; exit 1; fi
# Disallow overlay escape via top-level symlinks or arbitrary /etc and /usr/bin.
# A reviewed BSP can still include relative symlinks inside module/firmware trees.
python3 "$repo/scripts/validate-bsp.py" "$bsp"
mkdir -p "$repo/work" "$repo/dist"
work="$(mktemp -d "$repo/work/pack.XXXXXXXX")"
mkdir -p "$work/root" "$work/sd/bootloader/ini" "$work/sd/switchroot/kalios"
tar --numeric-owner --xattrs --acls -xJf "$rootfs_artifact/rootfs.tar.xz" -C "$work/root"
# Kali has merged /usr; normalize module/firmware placement rather than copying
# the donor's top-level /lib symlink or /lib directory over Kali's.
for prefix in usr/lib lib; do
  for section in modules firmware; do
    src="$bsp/overlay/$prefix/$section"
    if [[ -d "$src" ]]; then
      mkdir -p "$work/root/usr/lib/$section"
      rsync -aHAX "$src/" "$work/root/usr/lib/$section/"
    fi
  done
done
if [[ -d "$bsp/overlay/boot" ]]; then rsync -aHAX "$bsp/overlay/boot/" "$work/root/boot/"; fi
cp -a "$bsp/bootstack/." "$work/sd/switchroot/kalios/"
install -m 644 "$repo/config/hekate-kalios.ini" "$work/sd/bootloader/ini/kalios.ini"
mkdir -p "$work/root/usr/share/kalios-switch"
install -m 644 "$bsp/source.txt" "$work/root/usr/share/kalios-switch/bsp-source.txt"
install -m 644 "$bsp/kernel-release.txt" "$work/root/usr/share/kalios-switch/kernel-release.txt"
depmod -b "$work/root" "$release"
out="$(mktemp -d "$repo/dist/kalios-switch-experimental.XXXXXXXX")"
tar --numeric-owner --xattrs --acls -C "$work/root" -cJf "$out/rootfs.tar.xz" .
tar -C "$work/sd" -czf "$out/sd-files.tar.gz" .
cp "$bsp/source.txt" "$out/bsp-source.txt"
printf 'Target: Mariko / Hekate L4T\nKernel: %s\nStatus: experimental, no hardware boot test\n' "$release" > "$out/build-info.txt"
(cd "$out" && sha256sum rootfs.tar.xz sd-files.tar.gz bsp-source.txt build-info.txt > SHA256SUMS)
echo "Experimental artifact: $out"
echo 'Review boot paths, kernel ABI, initramfs and DTBs against your tested BSP. Do not flash to eMMC.'
