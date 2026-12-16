#!/usr/bin/env bash
# Build the early userspace from a freshly verified Kali ARM64 rootfs artifact.
# Output is static BusyBox, our own init and the two required early USB firmware files.
# Firmware is read from the pinned donor ramdisk; do not redistribute the result.
set -Eeuo pipefail
export LC_ALL=C
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
rootfs="$(realpath -e -- "${1:?ROOTFS_ARTIFACT_DIR required}")"
output="$(realpath -m -- "${2:?OUTPUT_INITRAMFS required}")"
donor="$(realpath -e -- "${3:?PINNED_DONOR_INITRAMFS required}")"
[[ ! -e "$output" ]]
(cd "$rootfs" && sha256sum --strict -c SHA256SUMS)
for cmd in tar readelf cpio gzip mkimage dumpimage; do command -v "$cmd" >/dev/null; done
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
trap 'echo "Initramfs assembly failed at line $LINENO" >&2' ERR
mkdir -p "$tmp/tree"/{bin,sbin,dev,newroot,proc,sys,tmp,probe,lib/firmware}
tar -tJf "$rootfs/rootfs.tar.xz" > "$tmp/members"
mapfile -t bb < <(grep -E '^(\./)?(usr/)?bin/busybox$' "$tmp/members")
[[ "${#bb[@]}" == 1 ]] || { echo 'Expected exactly one busybox executable in the rootfs' >&2; exit 1; }
tar -xJOf "$rootfs/rootfs.tar.xz" "${bb[0]}" > "$tmp/tree/bin/busybox"
chmod 755 "$tmp/tree/bin/busybox"
readelf -h "$tmp/tree/bin/busybox" > "$tmp/elf"
grep -Eq 'Machine:.*AArch64' "$tmp/elf"
readelf -l "$tmp/tree/bin/busybox" > "$tmp/program-headers"
if grep -q INTERP "$tmp/program-headers"; then echo 'BusyBox must be statically linked' >&2; exit 1; fi
# Check that the signed Kali package really supplies all the early applets.
case "$(uname -m)" in
  aarch64|arm64) "$tmp/tree/bin/busybox" --list > "$tmp/applets" ;;
  x86_64) qemu-aarch64-static "$tmp/tree/bin/busybox" --list > "$tmp/applets" ;;
  *) echo 'Unsupported initramfs assembly host' >&2; exit 1 ;;
esac
for applet in sh mount umount sleep cat dd od tr grep uname switch_root; do
  grep -Fxq "$applet" "$tmp/applets" || { echo "Required BusyBox applet missing: $applet" >&2; exit 1; }
  ln -s busybox "$tmp/tree/bin/$applet"
done
# Both Tegra X1 and Mariko early XUSB firmware were observed in the pinned
# donor initramfs. Extract by exact member name; never run its init scripts.
dumpimage -T ramdisk -p 0 -o "$tmp/donor.gz" "$donor"
gzip -dc "$tmp/donor.gz" | cpio -it --quiet > "$tmp/donor-members"
for firmware in tegra21x_xusb_firmware tegra210b01_xusb_firmware; do
  mapfile -t matches < <(grep -E "^(\./)?lib/firmware/$firmware$" "$tmp/donor-members")
  [[ "${#matches[@]}" == 1 ]] || { echo "Missing or ambiguous early firmware: $firmware" >&2; exit 1; }
  gzip -dc "$tmp/donor.gz" | cpio -i --quiet --to-stdout "${matches[0]}" > "$tmp/tree/lib/firmware/$firmware"
  test -s "$tmp/tree/lib/firmware/$firmware"
done
install -m 755 "$repo/files/initramfs-init" "$tmp/tree/init"
(cd "$tmp/tree" && find . -print0 | sort -z | cpio --null -o -H newc --owner=0:0 --reproducible) | gzip -n -9 > "$tmp/initramfs.gz"
mkimage -A arm64 -O linux -T ramdisk -C gzip -a 0 -e 0 -n 'KaliOS SD-only initramfs' -d "$tmp/initramfs.gz" "$output"
dumpimage -l "$output"
