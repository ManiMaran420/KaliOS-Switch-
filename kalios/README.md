# KaliOS-Switch

**Experimental native Kali Linux ARM64 port for Nintendo Switch V2 (Mariko / T210B01) with Hekate.**

This is an independent build project, not an official Kali or Switchroot release.
The initial target is a separate microSD ext4 partition, with the original Nintendo OS, existing Atmosphère/Hekate configuration and emuMMC left intact.

## Status

| Component | State |
| --- | --- |
| Kali Rolling ARM64 rootfs builder | Built successfully on native ARM64 CI |
| Minimal and XFCE userspace profiles | Implemented; package availability to be checked by build |
| GitHub Actions rootfs builds | Successful base rootfs builds and donor BSP check |
| Separate Hekate L4T boot entry | Implemented using documented keys |
| Switchroot BSP overlay packaging | Experimental; separately compiles L4S kernel and assembles matching modules and initramfs |
| ARM64 SD-only initramfs | Built and verified in native ARM64 CI |
| ext4 split Hekate archive packaging | Passed file-only test with reference donor kernel |
| L4S kernel compile | See current **Compile L4S Mariko kernel** workflow; do not treat an in-progress run as success |
| Native Kali boot on Mariko | Not yet hardware-tested |
| Touch, Joy-Con, audio, Wi-Fi, GPU, suspend | Pending hardware validation |
| NAND/eMMC flashing | Explicitly out of scope |

**A root filesystem is not a bootable Switch image.** A generic Kali ARM image or generic distro kernel must not be used in place of a compatible Switchroot bootstack. The existing L4T kernel can also be too old for parts of modern Kali userspace; tests are required before considering this a release.

## Build architecture

```text
Kali signed ARM64 package repository
  -> isolated debootstrap
  -> base / XFCE rootfs archive + package manifest + SHA256SUMS
  -> reviewed Switchroot Mariko BSP (user-supplied)
  -> experimental rootfs and FAT32 SD files
  -> separate Hekate KaliOS entry -> L4T loader -> ATF/U-Boot
  -> Switch kernel + device tree + initramfs -> Kali userspace
```

## 1. Build on Windows 11 / WSL2 or Linux

Clone this project when the remote exists, then use an ordinary Linux filesystem (e.g. `~/KaliOS-Switch`, not `/mnt/c`). On native arm64 Linux no emulator is necessary.

```bash
cd kalios
sudo bash scripts/install-deps.sh
bash scripts/verify-host.sh
bash tests/check.sh
sudo bash scripts/build-rootfs.sh base
```

For XFCE, replace `base` with `desktop`. The base profile is the first boot target; add the desktop only after console boot works. The scripts use the official Kali archive signing key, fail closed on missing signatures, and never write a block device. Rolling package versions change over time; the package manifest provides build traceability, not bit-for-bit reproducibility.

WSL2 must support private mount namespaces and registered ARM64 binfmt (QEMU). If these fail, use an Ubuntu VM or a native ARM64 runner. The GitHub Actions workflow can build the rootfs on a native ARM64 runner, subject to your account's runner availability. Start it manually from **Actions → Build Kali ARM64 rootfs**.

## 2. Integrate the exact Switchroot BSP

See [upstream integration](docs/UPSTREAM-INTEGRATION.md) for automatic pinned BSP fetching, a safe data-only candidate extractor, and optional Hekate split-image packaging. No vendor maintainer scripts are executed.


Read [docs/BSP.md](docs/BSP.md) before proceeding. Supply a reviewed matching bootstack and rootfs driver overlay for Mariko, then:

```bash
sudo bash scripts/pack-bsp.sh dist/kalios-arm64-base-YYYYMMDDTHHMMSSZ inputs/bsp
```

This generates an **experimental**, checksummed rootfs archive and SD boot files. It does not magically port Ubuntu/Fedora binary packages to Kali, recompile a kernel, or guarantee hardware boot.

## 3. Build the combined experimental Hekate candidate

After the **Compile L4S Mariko kernel** workflow succeeds, **Assemble Hekate experimental candidate** automatically builds the native Kali ARM64 rootfs, SD-only initramfs, and checks the combined ext4 image and archive. It uploads checksums and a report, not donor bootloader/firmware files. The kernel artifact and integration rootfs artifact can be downloaded separately under Actions.

On a supported Linux build host, extract those artifacts into directories and run:

```bash
sudo bash kalios/scripts/install-deps.sh
sudo env KALIOS_EXPERIMENTAL_BUILD=1 bash kalios/scripts/build-hekate-candidate.sh /path/to/rootfs-artifact /path/to/kernel-artifact
```

This fetches the pinned donor inputs and constructs the combined experimental archive as files under `kalios/dist`. The freshly compiled kernel, its DT image and its exact module tree replace the donor equivalents. The custom initramfs accepts only an ext4 microSD partition labelled `SWR-KALI`; eMMC is not selected. No physical device is modified during build. New Kali systemd on the backported 4.9 kernel remains unverified on hardware. Treat this as a lab development image, not a finished release.

## 4. Test on a spare SD card

Read [docs/INSTALL.md](docs/INSTALL.md). A console-only first-boot setup requires a connected physical keyboard; offline user provisioning remains supported. First verify the existing Switchroot Linux installation boots normally on your switch, and back up your SD and original system. Use a separate, empty ext4 partition with label `SWR-KALI`. No `dd`, partitioning or formatting commands are shipped.

## Source and credits

- Hekate: https://github.com/CTCaer/hekate
- Switchroot bootstack: https://wiki.switchroot.org/wiki/linux/linux-bootstack-documentation
- Boot configuration: https://wiki.switchroot.org/wiki/linux/linux-boot-configuration
- Partition layout: https://wiki.switchroot.org/wiki/documentation/partition-docs
- Switchroot Ubuntu build scripts (reference only): https://github.com/theofficialgman/l4t-image-buildscripts
- Kali ARM build docs: https://www.kali.org/docs/development/arm-build-scripts/
- Kali ARM chroot: https://www.kali.org/docs/development/kali-linux-arm-chroot/
- Official Kali signing key: https://www.kali.org/docs/introduction/download-images-securely/

No third-party firmware, keys, Nintendo content, or binary BSP blobs are included. Preserve upstream licenses and redistribution terms when integrating components. Use Kali tools only on systems you own or have permission to assess.
