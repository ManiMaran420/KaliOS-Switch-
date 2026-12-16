# Roadmap

## Phase 0 — independently verifiable build
- [x] Project layout, minimal/XFCE profiles and Hekate entry
- [x] Archive signing-key verification and build manifest
- [x] CI workflow and static tests
- [ ] Successful native ARM64 userspace build in CI

## Phase 1 — first boot on the Mariko V2
- [ ] Pin exact donor L4T source versions and record license information
- [ ] Inventory tested donor kernel config, firmware, modules, bootstack and DTBs
- [ ] Resolve donor initramfs and root partition label handling
- [ ] Boot Kali console on separate SD (no eMMC)
- [ ] Check kernel/userspace compatibility; address incompatibilities without disabling security features

## Phase 2 — full handheld usability
- [ ] Wi-Fi and Bluetooth/Joy-Con
- [ ] Touch and display
- [ ] Audio, dock, USB and charging
- [ ] Stock-clock thermals and suspend/resume
- [ ] XFCE, on-screen keyboard, GPU acceleration if compatible

## Phase 3 — distribution
- [ ] Test Kali upgrades without breaking pinned BSP
- [ ] Rebuild and pin component source revisions
- [ ] License review and release checksums
- [ ] Reproducible Hekate-installable image for dedicated blank SD, only after hardware validation
