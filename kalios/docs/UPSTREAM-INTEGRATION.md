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
