# Upstream integration audit

The original fork is an Ubuntu L4T Jammy/Noble image builder; its Ubuntu scripts are preserved as reference, not called in the Kali build.

## Findings from the fork

- `scripts/apply.sh` selects fixed Ubuntu variants and Ubuntu preinstalled rootfs files.
- `scripts/nv-apply-debs.sh` configures the Noble/Jammy L4T APT component, installs `nintendo-switch-meta`, and performs Ubuntu-specific package downgrades.
- `scripts/create_image.sh` creates an ext4 filesystem, splits it into `l4t.00`, `l4t.01`, etc., and uses `/opt/switchroot/bootstack` for the FAT32 boot files.
- `switch-bsp` is the published Switch L4T bootstack and kernel package; the Noble index describes it as version 5.1.2-34+24.04. It depends on a matching NVIDIA BSP generation.
- `nvidia-l4t-firmware` supplies corresponding 32.3.1 firmware.
- The donor meta-package also references ALSA UCM, touchscreen, dock, Joy-Con and desktop integration packages, which must be reviewed and ported individually.

## Strategy

The Kali pipeline never mixes Ubuntu and Kali APT sources. The pinned upstream packages are fetched only to extract data and inventory content; no Ubuntu maintainers' scripts, downgrades, or NVIDIA userspace packages run against Kali. The first boot candidate only attempts kernel, initramfs, DTBs, bootloader, modules, and firmware. It intentionally does not promise audio, graphics acceleration or Joy-Con input.

The public CI BSP audit has no BSP binary upload. Local packaging optionally combines user-authorized BSP assets and Kali userspace. Verify redistribution rights before publishing any bootable bundle.

**Compatibility risk:** The NVIDIA L4T kernel family is based on Linux 4.9. Its exact donor kernel version and backports must be checked against current Kali systemd/glibc and kernel feature requirements. A successful rootfs build or archive assembly does not establish a successful boot. Keep a console-first test. If needed, use a suitably maintained Switchroot kernel with tested modern userspace backports; do not turn off security mechanisms solely to make outdated components boot.

## Local experimental build path

Run from the root of your GitHub fork (use a Linux filesystem):

```bash
sudo bash kalios/scripts/install-deps.sh
sudo bash kalios/scripts/build-rootfs.sh base
bash kalios/scripts/fetch-bsp.sh
python3 kalios/scripts/prepare-upstream-bsp.py kalios/inputs/bsp-download kalios/inputs/bsp
python3 kalios/scripts/validate-bsp.py kalios/inputs/bsp
sudo bash kalios/scripts/pack-bsp.sh kalios/dist/<actual-rootfs-build-directory> kalios/inputs/bsp
sudo bash kalios/scripts/make-hekate-image.sh kalios/dist/<actual-experimental-pack-directory>
```

Preparation fails on a missing or ambiguous bootstack or module release instead of manufacturing files. Inspect the package inventories and supply the reviewed manual BSP directory if extraction differs. A first hardware boot may fail if the donor initramfs contains distro-specific root paths or requires missing files. For safety, don't overwrite the SD used by existing Ubuntu/Fedora/Atmosphère.

Reference source:
- https://github.com/theofficialgman/l4t-image-buildscripts
- https://github.com/theofficialgman/l4t-debs
- https://github.com/theofficialgman/l4t-debs/blob/main/dists/l4t/noble/binary-arm64/Packages
- https://gitlab.com/switchroot/bootstack/documentation
- https://wiki.switchroot.org/wiki/linux/linux-boot-configuration

## Kernel modernization finding (December 2026)

The first CI package inventory confirms the donor kernel headers are `4.9.140-l4t`, and the modules archive is `/opt/switchroot/modules.tar.gz`. Kali's package tracker lists systemd 262.2-1 in Kali Rolling; upstream systemd now documents a 5.10 minimum kernel baseline. A plain 4.9 vendor kernel is therefore not a supported combination.

The Linux4Switch (L4S) project reports a working Fedora 44 / systemd 259 port using a heavily backported 4.9.140 kernel including cgroup v2, clone3, pidfd, and newer mount APIs. This is a credible Mariko-compatible kernel path but not evidence of compatibility with systemd 262. Its build inputs must be audited and pinned, and its matched bootstack/initramfs kept together.

- https://pkg.kali.org/pkg/systemd/news/
- https://github.com/systemd/systemd/blob/main/README
- https://azka.li/l4s-switch/
- https://gitlab.com/l4t-community/kernel/l4t-kernel-build-scripts

A new CI workflow audits the public L4S builder source and records its full revision without executing upstream scripts. The packer now refuses legacy combinations by default. For local, disposable SD development **only**, after explicitly reviewing the missing features, set `KALIOS_ACK_LEGACY_KERNEL=1` for the experimental pack step; this makes an archive, not evidence that it boots. Do not publish a release until the hardware test and modern kernel compatibility checks pass.

## Source-based L4S kernel compile

The GitHub runner successfully built the signed Kali ARM64 userspace (Kali Rolling; tested manifest includes systemd 262.2-1 and libc6 2.43-8). The corrected pinned Noble BSP inventory also passed. Those artifacts are not a complete bootable OS.

The next independent pipeline is **Compile L4S Mariko kernel**. It follows the audited L4S builder at revision `d2df54ddaf509ac6116556e89b988260c76755d0` (see https://gitlab.com/l4t-community/kernel/l4t-kernel-build-scripts). The L4S source references are in `config/l4s-sources.tsv`, with branch heads resolved into an exact source lock before compiling. The kernel target is the upstream Tegra Linux defconfig; CPU/GPU clocks are not modified.

Outputs are the kernel uImage, combined DT image (including the T210B01 Mariko revision), matching modules, exact kernel release, build config, source revisions, and checksums. Board firmware is kept separate pending license review. Successful compile still requires a matched initramfs and bootstack, systemd 262 runtime feature validation and real hardware boot. It does not justify releasing a known-good installer.


## Integrated experimental image workflow

After a successful L4S compile, the integration workflow builds the signed Kali rootfs on a native ARM64 runner with static BusyBox, verifies the source-locked kernel artifacts, fetches and checks the original donor packages, and assembles the matched kernel/DTBs/modules plus a new early userspace. Built-in SD/MMC, ext4 and initrd support are enforced. The new initramfs mounts only an SD-card partition with label SWR-KALI and hands off to Kali systemd. It does not import donor resize/update scripts or module archives. Because systemd 262 has not been tested on this kernel, image creation is explicitly lab-only. A successful CI filesystem and archive check is not a hardware boot.

The build runner tests the complete archive and saves the text-only report and Kali rootfs. Third-party firmware and bootloader binaries are fetched at local assembly time; redistribution rights have not been established. The kernel plus rootfs artifacts and the local assembler reproduce the candidate without publishing those donor assets.

## GCC 11 legacy vendor diagnostics

The initial source compile found hardened usercopy diagnostics and several ambiguous buffer/output variables. These were fixed at their declarations, while preserving all hardened usercopy checks. A subsequent keep-going compile exposed older Tegra and Linux code constructs diagnosed by newer GCC: packed member addresses, array-bounds warnings in legacy atomic/list macros, and fixed-width string copy truncation. For the experimental build, only those three warning classes remain warnings rather than errors. The diagnostics stay visible in CI logs; no ARM64 alignment exceptions or string handling behavior are changed. This is a compilation compatibility decision, not a proof of runtime safety. The exact build flags and patches are included in the kernel artifact.
