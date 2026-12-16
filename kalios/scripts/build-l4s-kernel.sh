#!/usr/bin/env bash
# L4S kernel compilation for Mariko, based on the audited upstream builder.
# Run as an ordinary user in an isolated CI/work directory.
# No flashing, source execution on the Switch, or overclock configuration.
set -Eeuo pipefail
export LC_ALL=C GIT_TERMINAL_PROMPT=0
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
lock="$(realpath -e -- "${1:?Usage: build-l4s-kernel.sh SOURCE_LOCK_TSV}")"
jobs="${JOBS:-$(nproc)}"
[[ "$jobs" =~ ^[1-9][0-9]*$ ]]
export ARCH=arm64
export CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}"
export KBUILD_BUILD_USER=kalios KBUILD_BUILD_HOST=ci
export KCFLAGS="-march=armv8-a+simd+crypto+crc -mtune=cortex-a57 --param=l1-cache-line-size=64 --param=l1-cache-size=32 --param=l2-cache-size=2048"
for cmd in git make "${CROSS_COMPILE}gcc" mkimage python3 depmod; do command -v "$cmd" >/dev/null; done
mkdir -p "$repo/work" "$repo/dist"
tree="$(mktemp -d "$repo/work/l4s-kernel.XXXXXXXX")"
out="$(mktemp -d "$repo/dist/kalios-l4s-kernel.XXXXXXXX")"
cp "$lock" "$out/source-lock.tsv"
trap 'printf "Kernel build stopped. Logs/artifacts: %s\nSources: %s\n" "$out" "$tree" >&2' ERR
while IFS=$'\t' read -r dest url sha ref; do
  [[ "$dest" == \#* || -z "$dest" ]] && continue
  [[ "$dest" =~ ^[A-Za-z0-9._/-]+$ && "$dest" != /* && "$dest" != *..* && "$sha" =~ ^[0-9a-f]{40}$ ]]
  [[ "$url" == https://gitlab.com/l4t-community/kernel/* || "$url" == https://gitlab.com/switchroot/kernel/* || "$url" == https://android.googlesource.com/platform/system/libufdt ]]
  target="$tree/$dest"
  [[ ! -e "$target" ]]
  mkdir -p "$target"
  git -C "$target" init -q
  git -C "$target" remote add origin "$url"
  git -C "$target" fetch --no-tags --depth=1 origin "$sha"
  git -C "$target" checkout -q --detach FETCH_HEAD
  [[ "$(git -C "$target" rev-parse HEAD)" == "$sha" ]]
done < "$lock"
test -f "$tree/kernel-4.9/Makefile"
test -f "$tree/tools/libufdt/utils/src/mkdtboimg.py"
cd "$tree/kernel-4.9"
# GCC 11 diagnoses the destination of copy_from_user() as potentially
# uninitialized when hardened usercopy checks its address in register_write().
# Initialize only the affected local buffer; preserve hardened usercopy,
# all driver behavior and the compiler's error policy.
python3 - <<'PYFIX'
from pathlib import Path
import re
p = Path("drivers/clk/tegra/clk-dfll.c")
s = p.read_text()
m = re.search(r"\bregister_write\s*\([^;{}]*\)\s*\{", s)
if not m:
    raise SystemExit("Expected Tegra register_write function not found")
tail = s[m.end():]
end = re.search(r"^\}", tail, re.M)
if not end:
    raise SystemExit("Cannot locate register_write function end")
body = tail[:end.start()]
old = r"\bchar\s+buf\[80\]\s*;"
patched, count = re.subn(old, "char buf[80] = { 0 };", body)
if count != 1:
    raise SystemExit("Expected exactly one Tegra register_write buffer")
p.write_text(s[:m.end()] + patched + tail[end.start():])
print("Initialized Tegra clock driver register_write buffer")
PYFIX
git diff -- drivers/clk/tegra/clk-dfll.c > "$out/tegra-dfll-gcc11.patch"
test -s "$out/tegra-dfll-gcc11.patch"
gcc_version="$("${CROSS_COMPILE}gcc" --version | head -n1)"
printf 'Compiler: %s\n' "$gcc_version" | tee "$out/toolchain.txt"
make tegra_linux_defconfig
cp .config "$out/kernel.config"
make -j"$jobs" prepare tegra-dtstree="../hardware/nvidia"
make -j"$jobs" modules_prepare tegra-dtstree="../hardware/nvidia"
make -j"$jobs" drivers/clk/tegra/clk-dfll.o tegra-dtstree="../hardware/nvidia"
make -j"$jobs" zImage tegra-dtstree="../hardware/nvidia"
make -j"$jobs" dtbs tegra-dtstree="../hardware/nvidia"
make -j"$jobs" modules tegra-dtstree="../hardware/nvidia"
release="$(make -s kernelrelease)"
[[ "$release" =~ ^[0-9][A-Za-z0-9._+-]{0,127}$ ]]
printf '%s\n' "$release" > "$out/kernel-release.txt"
cp .config "$out/kernel.config"
mkimage -A arm64 -O linux -T kernel -C gzip -a 0x80200000 -e 0x80200000 -n "KaliOS-L4S" \
  -d arch/arm64/boot/zImage "$out/uImage"
python3 "$tree/tools/libufdt/utils/src/mkdtboimg.py" create "$out/nx-plat.dtimg" --page_size=1000 \
  arch/arm64/boot/dts/tegra210-odin.dtb --id=0x4F44494E \
  arch/arm64/boot/dts/tegra210b01-odin.dtb --id=0x4F44494E --rev=0xb01 \
  arch/arm64/boot/dts/tegra210b01-vali.dtb --id=0x56414C49 \
  arch/arm64/boot/dts/tegra210b01-fric.dtb --id=0x46524947
stage="$tree/module-stage"
mkdir -p "$stage"
make modules_install INSTALL_MOD_STRIP=1 INSTALL_MOD_PATH="$stage" tegra-dtstree="../hardware/nvidia"
for name in build source; do
  [[ ! -L "$stage/lib/modules/$release/$name" ]] || rm "$stage/lib/modules/$release/$name"
done
test -d "$stage/lib/modules/$release"
depmod -b "$stage" "$release"
test -f "$stage/lib/modules/$release/modules.dep"
tar --numeric-owner --owner=0 --group=0 -C "$stage/lib" -czf "$out/modules.tar.gz" .
# Record critical baseline source and configuration evidence for later review.
# A grep hit or config flag isn't proof of runtime semantics.
{
  echo "Release: $release"
  grep -E '^CONFIG_(CGROUPS|CGROUP_BPF|CGROUP_SCHED|NAMESPACES|PID_NS|USER_NS|SECCOMP|EXT4_FS|MMC|DEVTMPFS)=' .config || true
  grep -nE '__NR_(clone3|pidfd_open|pidfd_send_signal|fsopen|fsconfig|fsmount|move_mount|close_range|openat2|futex_waitv)' include/uapi/asm-generic/unistd.h || true
} > "$out/compatibility-evidence.txt"
printf 'Compiled kernel/DTBs and modules only. Not a Hekate bootable image; matching bootstack and initramfs required.\n' > "$out/STATUS.txt"
(cd "$out" && sha256sum uImage nx-plat.dtimg modules.tar.gz kernel-release.txt kernel.config source-lock.tsv toolchain.txt tegra-dfll-gcc11.patch compatibility-evidence.txt STATUS.txt > SHA256SUMS)
echo "Kernel artifacts: $out"
