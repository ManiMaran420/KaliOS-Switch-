#!/usr/bin/env bash
set -euo pipefail
if (( EUID != 0 )); then echo 'Run with sudo on Ubuntu/Debian Linux.' >&2; exit 1; fi
apt-get update
apt-get install -y --no-install-recommends debootstrap ca-certificates curl gnupg xz-utils rsync tar file kmod util-linux python3 e2fsprogs p7zip-full cpio u-boot-tools binutils
case "$(uname -m)" in
  aarch64|arm64) ;;
  x86_64) apt-get install -y --no-install-recommends qemu-user-static binfmt-support ;;
  *) echo 'Unsupported build architecture' >&2; exit 1 ;;
esac
