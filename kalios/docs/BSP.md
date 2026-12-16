# Board support package (BSP) contract

Target: Switch V2 Mariko (T210B01, HAC-001-01). Use an upstream Switchroot release already demonstrated on this device. The L4T loader, ARM Trusted Firmware, U-Boot, kernel, DTBs, initramfs, kernel modules and firmware must belong to a mutually compatible release. The project's boot entry is independent of existing distro entries.

Prefer a currently working donor SD configuration and upstream build sources. Check their licenses before redistributing. Do not copy entire Ubuntu rootfs over Kali or add Ubuntu repositories to Kali.

Inputs are deliberately external:

```text
inputs/bsp/
  bootstack/            complete distro boot directory (reviewed for new path)
  overlay/
    boot/               kernel/initramfs/DTBs if required by that bootstack
    usr/lib/modules/<exact-release>/...
    usr/lib/firmware/...
  kernel-release.txt    e.g. exact output of uname -r on donor; not a guessed value
  source.txt            URLs, versions, commit IDs, donor release and licenses
  SHA256SUMS
```

A legacy donor may use `lib/modules` and `lib/firmware`; these will be normalized into Kali's merged-/usr layout. The complete bootstack may use other file names; retain its actual names rather than inventing kernel or DTB files. Remove build/source symlinks pointing to donor-only locations.

Inspect every donor bootstack reference to its original directory, filesystem label, initramfs or root device. Adapt paths to `/switchroot/kalios/` and label `SWR-KALI` as appropriate for the release. Hekate passes these values, but some files can also have hard-coded paths. Confirm the kernel has ext4, MMC/SD, required rootfs features and a usable console. Validate the donor initramfs loads the proper kernel modules, and check its root device discovery. A donor initramfs can be incompatible with the new userspace or need regeneration from actual upstream tooling.

Generate the file checksum list **only after independently verifying the donor's origin**:

```bash
cd inputs/bsp
{ find bootstack overlay -type f -print0; printf '%s\0' kernel-release.txt source.txt; } \
  | sort -z | xargs -0 sha256sum > SHA256SUMS
```

The packer validates regular file checksums and rejects unexpected overlay paths, special files and escaping symlinks. Review relative module/firmware symlinks independently (not hashed as separate files). This is a local integrity manifest, not proof of authenticity.

The initial overlay intentionally accepts only boot, kernel modules and firmware. Other required userspace components (e.g. controller daemons, Tegra graphics/EGL, sound UCM configuration, power management) need explicit Kali-compatible packaging and integration. Proprietary Tegra user libraries may depend on the exact donor ABI and cannot be assumed compatible with Kali Rolling.

## First milestones

1. Preserve and document the donor version/configuration.
2. Boot a minimal console with the existing kernel, DTB and initramfs.
3. Verify rootfs label resolution and module loading.
4. Test storage, Wi-Fi, Bluetooth, audio, USB, touch and controllers.
5. Establish graphics acceleration or a working framebuffer before adding XFCE.
6. Revisit kernel modernization only after known-good baseline and compatibility tests.
