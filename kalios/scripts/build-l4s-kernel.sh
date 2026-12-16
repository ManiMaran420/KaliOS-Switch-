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
# Legacy vendor drivers intentionally use packed wire descriptors, fixed-width
# protocol strings, and old ARM64 atomic/list macros. GCC >= 8 diagnoses these
# constructs more aggressively than the original L4T GCC7 toolchain.
# Keep diagnostics visible, but do not promote these three observed classes
# to errors. All other -Werror diagnostics (including uninitialized) remain.
export KCFLAGS="-march=armv8-a+simd+crypto+crc -mtune=cortex-a57 --param=l1-cache-line-size=64 --param=l1-cache-size=32 --param=l2-cache-size=2048 -Wno-error=address-of-packed-member -Wno-error=array-bounds -Wno-error=stringop-truncation"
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
# GCC 11 assumes a const void * argument might read the buffer. This helper
# checks addresses, stack/heap boundaries and allocator metadata instead of
# reading the buffer contents. The access(none, 1) annotation is the GCC
# object-size-checking contract and keeps all hardened usercopy checks active.
# Also explicitly initialize the newly reported NVIDIA BPMP debug buffer.
python3 - <<'PYFIX'
from pathlib import Path
import re
p = Path("include/linux/thread_info.h")
s = p.read_text()
pat = r"(extern\s+void\s+__check_object_size\s*\(const void \*ptr,\s*unsigned long n,\s*bool to_user\))\s*;"
replacement = r"""\1
#if defined(__GNUC__) && !defined(__clang__) && __GNUC__ >= 10
    __attribute__((access(none, 1)))
#endif
    ;"""
s, n = re.subn(pat, replacement, s)
if n != 1:
    raise SystemExit("Expected hardened usercopy helper declaration not found")
p.write_text(s)
q = Path("../nvidia/drivers/firmware/tegra/fwdebug.c")
s = q.read_text()
m = re.search(r"\bbpmp_mrq_write\s*\([^;{}]*\)\s*\{", s)
if not m:
    raise SystemExit("Expected BPMP firmware debug write function not found")
tail = s[m.end():]
end = re.search(r"^\}", tail, re.M)
if not end:
    raise SystemExit("Cannot locate BPMP write function end")
body = tail[:end.start()]
body, n = re.subn(r"(char\s+buf\[MSG_DATA_COUNT\s*\*\s*11\s*\+\s*1\s*\+\s*1\])\s*;", r"\1 = { 0 };", body)
if n != 1:
    raise SystemExit("Expected exactly one BPMP write buffer")
q.write_text(s[:m.end()] + body + tail[end.start():])
print("Annotated hardened usercopy and initialized BPMP firmware debug buffer")
PYFIX
git diff -- include/linux/thread_info.h > "$out/hardened-usercopy-gcc11.patch"
git -C ../nvidia diff -- drivers/firmware/tegra/fwdebug.c > "$out/tegra-fwdebug-gcc11.patch"
test -s "$out/hardened-usercopy-gcc11.patch"
test -s "$out/tegra-fwdebug-gcc11.patch"
# Initialize the two additional genuinely ambiguous output variables from
# the exhaustive make -k log. Do not suppress uninitialized diagnostics.
python3 - <<'PYFIX'
from pathlib import Path
import re
def init_var(path, name, decl, replacement):
    p = Path(path)
    s = p.read_text()
    m = re.search(r"\b" + name + r"\s*\([^;{}]*\)\s*\{", s)
    if not m:
        raise SystemExit("Expected function not found: " + name)
    tail = s[m.end():]
    end = re.search(r"^\}", tail, re.M)
    if not end:
        raise SystemExit("Expected function end not found: " + name)
    body, count = re.subn(decl, replacement, tail[:end.start()])
    if count != 1:
        raise SystemExit("Expected unique variable declaration: " + name)
    p.write_text(s[:m.end()] + body + tail[end.start():])
init_var("../nvidia/drivers/firmware/tegra/bpmp_tty.c", "bpmp_tty_write_room", r"\bunsigned char dummy\s*;", "unsigned char dummy = 0;")
init_var("drivers/usb/storage/transport.c", "usb_stor_bulk_srb", r"\bunsigned int partial\s*;", "unsigned int partial = 0;")
PYFIX
git diff -- drivers/usb/storage/transport.c > "$out/usb-storage-gcc11.patch"
git -C ../nvidia diff -- drivers/firmware/tegra/bpmp_tty.c > "$out/bpmp-tty-gcc11.patch"
test -s "$out/usb-storage-gcc11.patch"
test -s "$out/bpmp-tty-gcc11.patch"
printf '%s\n' "$KCFLAGS" > "$out/compiler-flags.txt"
gcc_version="$("${CROSS_COMPILE}gcc" --version | head -n1)"
printf 'Compiler: %s\n' "$gcc_version" | tee "$out/toolchain.txt"
cc="${CROSS_COMPILE}gcc"
if command -v ccache >/dev/null; then
  export CCACHE_BASEDIR="$tree" CCACHE_NOHASHDIR=true
  cc="ccache $cc"
fi
kmake() { make CC="$cc" "$@"; }
kmake tegra_linux_defconfig
cp .config "$out/kernel.config"
kmake -j"$jobs" prepare tegra-dtstree="../hardware/nvidia"
kmake -j"$jobs" modules_prepare tegra-dtstree="../hardware/nvidia"
kmake -j"$jobs" drivers/clk/tegra/clk-dfll.o tegra-dtstree="../hardware/nvidia"
kmake -k -j"$jobs" zImage tegra-dtstree="../hardware/nvidia"
kmake -k -j"$jobs" dtbs tegra-dtstree="../hardware/nvidia"
kmake -k -j"$jobs" modules tegra-dtstree="../hardware/nvidia"
release="$(kmake -s kernelrelease)"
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
kmake modules_install INSTALL_MOD_STRIP=1 INSTALL_MOD_PATH="$stage" tegra-dtstree="../hardware/nvidia"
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
(cd "$out" && sha256sum uImage nx-plat.dtimg modules.tar.gz kernel-release.txt kernel.config source-lock.tsv toolchain.txt tegra-dfll-gcc11.patch hardened-usercopy-gcc11.patch tegra-fwdebug-gcc11.patch usb-storage-gcc11.patch bpmp-tty-gcc11.patch compiler-flags.txt compatibility-evidence.txt STATUS.txt > SHA256SUMS)
echo "Kernel artifacts: $out"
