#!/usr/bin/env bash
# Build Kali userspace only. This never partitions or flashes any device.
set -Eeuo pipefail
umask 022
export LC_ALL=C
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
profile="${1:-base}"
case "$profile" in base|desktop) ;; *) echo 'Usage: sudo scripts/build-rootfs.sh [base|desktop]' >&2; exit 2 ;; esac
(( EUID == 0 )) || { echo 'Root required for chroot.' >&2; exit 1; }
# Always isolate mounts from the host.
if [[ "${KALIOS_PRIVATE_MOUNTS:-}" != 1 ]]; then
  exec unshare --mount --propagation private env KALIOS_PRIVATE_MOUNTS=1 bash "$0" "$profile"
fi
for cmd in debootstrap gpg curl tar mount umount chroot mountpoint; do
  command -v "$cmd" >/dev/null || { echo "Missing dependency: $cmd" >&2; exit 1; }
done
mkdir -p "$repo/work" "$repo/dist"
work="$(mktemp -d "$repo/work/rootfs-$profile.XXXXXXXX")"
rootfs="$work/rootfs"
mkdir -p "$rootfs" "$work/gnupg"
chmod 700 "$work/gnupg"
mounts=()
cleanup() {
  local status=$?
  for (( i=${#mounts[@]}-1; i>=0; i-- )); do
    umount "${mounts[i]}" || printf 'WARNING: unmount manually: %s\n' "${mounts[i]}" >&2
  done
  if (( status != 0 )); then printf 'Build failed; working directory retained: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
retry() {
  local attempt
  for attempt in 1 2 3; do
    "$@" && return 0
    printf 'Attempt %d failed: %s\n' "$attempt" "$1" >&2
    sleep "$((attempt * 5))"
  done
  return 1
}

key_fingerprint=827C8569F2518CC677FECA1AED65462EC8D5E4C5
retry curl --fail --location --proto '=https' --proto-redir '=https' --tlsv1.2 --output "$work/archive-key.asc" https://archive.kali.org/archive-key.asc
gpg --batch --homedir "$work/gnupg" --import "$work/archive-key.asc"
gpg --batch --homedir "$work/gnupg" --with-colons --fingerprint "$key_fingerprint" | grep -Fxq "fpr:::::::::$key_fingerprint:"
gpg --batch --homedir "$work/gnupg" --export "$key_fingerprint" > "$work/kali-keyring.gpg"
test -s "$work/kali-keyring.gpg"
case "$(uname -m)" in
  aarch64|arm64) ;;
  x86_64)
    command -v qemu-aarch64-static >/dev/null || { echo 'ARM64 QEMU is missing' >&2; exit 1; }
    test -r /proc/sys/fs/binfmt_misc/qemu-aarch64 && grep -q '^enabled' /proc/sys/fs/binfmt_misc/qemu-aarch64 || {
      echo 'Enable ARM64 binfmt (WSL2 may require a VM or native arm64 runner).' >&2; exit 1;
    }
    ;;
  *) echo 'Unsupported build host' >&2; exit 1 ;;
esac

# Ubuntu's debootstrap may not have a kali-rolling alias; use the Debian sid
# bootstrap script with Kali's signed repository and actual suite.
script=/usr/share/debootstrap/scripts/kali-rolling
if [[ ! -f "$script" ]]; then script=/usr/share/debootstrap/scripts/sid; fi
test -f "$script"
debootstrap --arch=arm64 --foreign --variant=minbase --keyring="$work/kali-keyring.gpg" \
  kali-rolling "$rootfs" https://http.kali.org/kali "$script"
if [[ "$(uname -m)" == x86_64 ]]; then install -m 755 "$(command -v qemu-aarch64-static)" "$rootfs/usr/bin/qemu-aarch64-static"; fi
chroot "$rootfs" /debootstrap/debootstrap --second-stage
install -D -m 644 "$work/kali-keyring.gpg" "$rootfs/usr/share/keyrings/kali-archive-keyring.gpg"
printf 'deb [signed-by=/usr/share/keyrings/kali-archive-keyring.gpg] https://http.kali.org/kali kali-rolling main contrib non-free non-free-firmware\n' > "$rootfs/etc/apt/sources.list"
printf 'kalios-switch\n' > "$rootfs/etc/hostname"
cat > "$rootfs/etc/hosts" <<'EOT'
127.0.0.1 localhost
127.0.1.1 kalios-switch
::1 localhost ip6-localhost ip6-loopback
EOT
cat > "$rootfs/etc/fstab" <<'EOT'
LABEL=SWR-KALI / ext4 defaults,noatime 0 1
EOT
printf '#!/bin/sh\nexit 101\n' > "$rootfs/usr/sbin/policy-rc.d"
chmod 755 "$rootfs/usr/sbin/policy-rc.d"
# Mount only essentials, scoped to the private mount namespace.
mkdir -p "$rootfs/proc" "$rootfs/dev/pts" "$rootfs/sys"
mount -t proc proc "$rootfs/proc"; mounts+=("$rootfs/proc")
mount -t devpts -o newinstance,ptmxmode=0666,mode=0620 devpts "$rootfs/dev/pts"; mounts+=("$rootfs/dev/pts")
rm -f "$rootfs/etc/resolv.conf"
cp -L /etc/resolv.conf "$rootfs/etc/resolv.conf" 
mount -t sysfs -o ro sysfs "$rootfs/sys"; mounts+=("$rootfs/sys")
mapfile -t packages < <(grep -Ev '^([[:space:]]*#|[[:space:]]*$)' "$repo/config/packages-base.txt")
if [[ "$profile" == desktop ]]; then
  mapfile -t extra < <(grep -Ev '^([[:space:]]*#|[[:space:]]*$)' "$repo/config/packages-desktop.txt")
  packages+=("${extra[@]}")
fi
retry chroot "$rootfs" apt-get -o Acquire::Retries=3 update
retry chroot "$rootfs" env DEBIAN_FRONTEND=noninteractive apt-get -y --no-install-recommends install "${packages[@]}"
chroot "$rootfs" systemctl enable NetworkManager.service
# First boot at a console even for XFCE; graphics are a subsequent milestone.
chroot "$rootfs" systemctl set-default multi-user.target
# No shared default passwords or remote login. Provision a regular user before boot.
chroot "$rootfs" passwd -l root
install -D -m 755 "$repo/files/kalios-firstboot" "$rootfs/usr/local/sbin/kalios-firstboot"
install -D -m 644 "$repo/files/kalios-firstboot.service" "$rootfs/etc/systemd/system/kalios-firstboot.service"
chroot "$rootfs" systemctl enable kalios-firstboot.service
chroot "$rootfs" apt-get clean
rm -f "$rootfs/usr/sbin/policy-rc.d" "$rootfs/usr/bin/qemu-aarch64-static"
truncate -s 0 "$rootfs/etc/machine-id"
# Leave resolver to NetworkManager on boot; avoid leaking host config.
rm -f "$rootfs/etc/resolv.conf"
ln -s /run/NetworkManager/resolv.conf "$rootfs/etc/resolv.conf"
# Do not tar any live mount.
for (( i=${#mounts[@]}-1; i>=0; i-- )); do umount "${mounts[i]}"; unset "mounts[i]"; done
# Native architecture must be confirmed from rootfs dpkg metadata.
grep '^Architecture: arm64$' "$rootfs/var/lib/dpkg/status" >/dev/null
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
out="$repo/dist/kalios-arm64-$profile-$stamp"
mkdir "$out"
# dpkg package metadata is preserved without re-entering the ARM chroot.
awk '/^Package: / {p=$2} /^Version: / {v=$2} /^Architecture: / {a=$2} /^$/ {if(p && v) print p "\t" v "\t" a; p=v=a=""}' "$rootfs/var/lib/dpkg/status" | sort > "$out/packages.tsv"
printf 'profile=%s\nsuite=kali-rolling\narchitecture=arm64\nbuild_utc=%s\n' "$profile" "$stamp" > "$out/build-info.txt"
tar --numeric-owner --xattrs --acls --one-file-system -C "$rootfs" -cJf "$out/rootfs.tar.xz" .
(cd "$out" && sha256sum rootfs.tar.xz packages.tsv build-info.txt > SHA256SUMS)
printf 'Rootfs built: %s\nNot yet Switch-bootable: a matching L4T BSP is required.\n' "$out"
