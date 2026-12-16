#!/usr/bin/env bash
# End-to-end file-only Hekate candidate. No physical device access.
set -Eeuo pipefail
(( EUID == 0 )) || { echo "Run with sudo to preserve rootfs metadata." >&2; exit 1; }
[[ "${KALIOS_EXPERIMENTAL_BUILD:-0}" == 1 ]] || { echo "Set KALIOS_EXPERIMENTAL_BUILD=1 for an untested lab-only image." >&2; exit 1; }
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
rootfs="$(realpath -e -- "${1:?ROOTFS_ARTIFACT_DIR required}")"
kernel="$(realpath -e -- "${2:?KERNEL_ARTIFACT_DIR required}")"
mkdir -p "$repo/work" "$repo/dist"
work="$(mktemp -d "$repo/work/integration.XXXXXXXX")"
trap 'echo "Integration working files: $work" >&2' ERR
(cd "$rootfs" && sha256sum --strict -c SHA256SUMS)
(cd "$kernel" && sha256sum --strict -c SHA256SUMS)
bash "$repo/scripts/fetch-bsp.sh" "$work/download"
python3 "$repo/scripts/prepare-upstream-bsp.py" "$work/download" "$work/donor"
bash "$repo/scripts/build-initramfs.sh" "$rootfs" "$work/initramfs" "$work/donor/bootstack/initramfs"
python3 "$repo/scripts/assemble-l4s-bsp.py" "$work/donor" "$kernel" "$work/initramfs" "$work/bsp"
# Local lab opt-in only, not a bypass for release validation.
before="$(mktemp)"
find "$repo/dist" -maxdepth 1 -type d -name 'kalios-switch-experimental.*' | sort > "$before"
KALIOS_ACK_LEGACY_KERNEL=1 bash "$repo/scripts/pack-bsp.sh" "$rootfs" "$work/bsp"
mapfile -t packed < <(comm -13 "$before" <(find "$repo/dist" -maxdepth 1 -type d -name 'kalios-switch-experimental.*' | sort))
rm "$before"
[[ "${#packed[@]}" == 1 ]]
# Verify and construct the ext4 file, then the split archive. No actual SD or eMMC.
bash "$repo/scripts/make-hekate-image.sh" "${packed[0]}"
