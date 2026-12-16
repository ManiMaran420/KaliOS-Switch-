#!/usr/bin/env bash
# Provision an offline ARM64 Kali rootfs. Run on a trusted Linux build host.
set -Eeuo pipefail
(( EUID == 0 )) || { echo 'Run using sudo.' >&2; exit 1; }
(( $# == 2 )) || { echo "Usage: sudo $0 MOUNTED_KALI_ROOT USERNAME" >&2; exit 2; }
root="$(realpath -e -- "$1")"
name="$2"
[[ "$root" != / && "$name" =~ ^[a-z][a-z0-9_-]{0,30}$ ]]
mountpoint -q "$root" || { echo 'Must be the separate mounted Kali root partition.' >&2; exit 1; }
[[ "$(findmnt -n -o LABEL --target "$root")" == SWR-KALI ]] || { echo 'Wrong partition label.' >&2; exit 1; }
grep -q '^ID=kali$' "$root/etc/os-release"
grep -q '^Architecture: arm64$' "$root/var/lib/dpkg/status"
chroot "$root" useradd --create-home --shell /bin/bash --groups sudo "$name"
chroot "$root" passwd "$name"
echo 'User provisioned; root remains locked.'
