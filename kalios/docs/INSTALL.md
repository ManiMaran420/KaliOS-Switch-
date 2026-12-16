# Experimental installation and recovery

No image or bootstack in this repo has been tested on hardware yet. This is a developer test procedure, not a consumer-ready install.

1. Use a spare microSD card for the first hardware test. Back up Hekate configuration, Nintendo data and emuMMC, and verify your restoration method. Ensure your Mariko already boots Hekate through its existing working setup. Use a Hekate version compatible with the selected L4T release, as specified by its upstream guide.
2. Prepare a FAT32 data partition and a separate empty ext4 partition labeled `SWR-KALI`, following Switchroot partition documentation. Do not use the existing Ubuntu or Fedora partition. Hekate's partition manager can alter the partition table, so do not use it on an unbacked-up SD card.
3. Mount both partitions on a Linux host. Identify them by filesystem type, label and size (e.g. `lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS`). Verify they are on the intended **spare SD**. Do not use internal eMMC or an OS drive.
4. Verify the experimental artifact in its own directory with `sha256sum --strict -c SHA256SUMS`. Only extract archives you built from trusted sources.
5. Extract the packed rootfs archive with root permissions, numeric ownership, ACLs and extended attributes into the mounted empty ext4 partition. Never extract it to `/` or the FAT32 partition. Extract the separate SD archive to a temporary directory, inspect it, and copy only `switchroot/kalios/` and `bootloader/ini/kalios.ini` into their corresponding paths on FAT32; do not overwrite existing files.
6. Before booting, optionally provision a non-root user and a unique password with `sudo bash scripts/provision-user.sh /path/to/mounted/kalios myuser` on native ARM64 Linux or a correctly configured QEMU-enabled host. This script checks the partition label; root remains locked. If you skip offline provisioning, the experimental first-boot service prompts for an account on tty1 (a physical USB keyboard may be required). If the prompt is unavailable or fails, use offline provisioning. Do not create a shared default credential or enable SSH by default.
7. Unmount both partitions cleanly, insert the SD, and open the new **KaliOS (Mariko)** entry in Hekate's **More Configs**. If it does not boot, power down, return to the known-good SD and inspect the problem. Avoid changing clocks, voltages or eMMC contents to troubleshoot the first boot.

## Test checklist (on Kali)

```sh
uname -a
cat /etc/os-release
findmnt /
lsblk -f
cat /proc/device-tree/model
lsmod
systemctl --failed
journalctl -b -p warning
```

Collect diagnostics locally and redact hardware serial numbers, Wi-Fi credentials, and other private data before sharing. Validate suspend/resume and thermals at stock settings. Do not claim GPU acceleration simply because a desktop appears.

## Recovery

Nothing in the build scripts writes physical block devices. Remove the new SD boot entry or replace the spare SD with the original to return to the prior boot setup. If you decide to use a shared SD later, back up the entire card and plan the layout first.

The optional split-image packer creates `switchroot/install/l4t.00` and further pieces for Hekate. Only use the dedicated blank test microSD for the Hekate partition installer; it can overwrite a selected Linux partition. The packed image is not a validated release.
