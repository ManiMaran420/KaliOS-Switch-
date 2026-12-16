#!/usr/bin/env bash
set -euo pipefail
printf 'Host: %s\n' "$(uname -m)"
for tool in bash curl gpg debootstrap chroot tar rsync depmod python3; do
  if command -v "$tool" >/dev/null; then printf '[OK] %s\n' "$tool"; else printf '[MISSING] %s\n' "$tool"; fi
done
if [[ "$(uname -m)" == x86_64 ]]; then
  if [[ -r /proc/sys/fs/binfmt_misc/qemu-aarch64 ]]; then cat /proc/sys/fs/binfmt_misc/qemu-aarch64; else echo 'ARM64 binfmt not registered'; fi
fi
