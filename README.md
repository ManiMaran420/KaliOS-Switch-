<div align="center">
  <img src="kalios/docs/branding/banner.svg" alt="VORTEX NX — Break the Boundaries." width="720">
</div>

# VORTEX NX

**BREAK THE BOUNDARIES.**

Independent experimental Kali ARM64 development for Nintendo Switch V2 (Mariko). Native Linux, SD-only and hardware validation first.

**A fork of [theofficialgman/l4t-image-buildscripts](https://github.com/theofficialgman/l4t-image-buildscripts). Special thanks to theofficialgman, Switchroot, Linux4Switch, Kali Linux, OffSec, Hekate and every upstream contributor.**

[Identity](kalios/docs/branding/BRAND.md) · [Architecture](kalios/docs/branding/ARCHITECTURE.md) · [Roadmap](kalios/docs/branding/ROADMAP.md) · [Contributing](kalios/docs/branding/CONTRIBUTING.md) · [Attribution](kalios/docs/branding/NOTICE.md)

**Original project and upstream instructions follow unchanged.**

# KaliOS-Switch — Mariko / Hekate

Native Kali ARM64 development fork. The new, independent build pipeline lives in [`kalios/`](kalios/README.md).

- [Kali build instructions](kalios/README.md)
- [Switchroot BSP audit and integration](kalios/docs/UPSTREAM-INTEGRATION.md)
- [Hardware test and installation procedure](kalios/docs/INSTALL.md)
- [Roadmap](kalios/docs/ROADMAP.md)
- [Automated ARM64 build](../../actions/workflows/kalios-build.yml)

**Development status:** experimental. The Kali rootfs builder, pinned BSP extraction, Hekate configuration and local split-image tooling are implemented; successful CI and hardware boot remain to be verified. No eMMC/NAND flashing. The original Ubuntu build is retained below.

---

# l4t-image-buildscripts
 
This repo contains the buildscripts used to create Switchroot L4T Ubuntu Noble and Jammy images.

There are two steps to creating the images. First you need a clean ubuntu rootfs. Ubuntu (GNOME) ARM64 images for the Raspberry Pi from Ubuntu are available and are used instead of creating a ubuntu rootfs from scratch. Kubuntu and Ubuntu-Unity ARM64 rootfs do not exist and must be created from scratch. Next you create a hekate installable `7z` image with the custom switchroot packages added to the rootfs. The following are instructions for running two scripts that automate these processes.

To create a Kubuntu or Ubuntu-Unity rootfs from scratch run the following script:
`sudo ./scripts/nv_build_samplefs.sh --abi aarch64 --distro ubuntu --flavor kubuntu-desktop --version noble`<br />
the possible input for flavor is `kubuntu-desktop` and `ubuntu-unity-desktop` (noble only)<br />
the possible input for version is `noble` and `jammy` <br />
the script operates in the `output` folder of the root folder of this repo and that is where you will find the `tar.gz` rootfs when completed. Move that file into the `files/rootfs/noble` or `files/rootfs/jammy` for use in creating the `7z` image in the next step.

Ubuntu (GNOME) images are created starting with the official raspberry pi preinstalled image files.<br />
The ubuntu jammy version used is https://old-releases.ubuntu.com/releases/22.04/ubuntu-22.04.3-preinstalled-desktop-arm64+raspi.img.xz<br />
The ubuntu noble version used is https://cdimage.ubuntu.com/releases/noble/release/ubuntu-24.04-preinstalled-desktop-arm64+raspi.img.xz<br />
Download the corresponding image to the folder `files/rootfs/jammy` or `files/rootfs/noble` and decompress the img.xz so you have an img

the script to build the `7z` image archive can be run as such:
`./scripts/apply.sh kde-noble` where possible input is  `gnome-jammy` `gnome-noble` `kde-noble` and `unity-noble`<br />
the script operates in the `output` folder of the root folder of this repo and that is where you will find the `7z` image archive when completed
