# Architecture

**Native Linux. Separate storage. Verified components.**

```text
Signed Kali ARM64 repositories
  -> isolated rootfs builder
  -> verified Switchroot / Linux4Switch kernel and BSP
  -> matching modules, DTBs and SD initramfs
  -> experimental Hekate SD boot candidate
```

- Target: Nintendo Switch V2 (Mariko / T210B01).
- Preserve the original Ubuntu L4T image builder as upstream reference.
- Keep Kali and Ubuntu package sources separate; pin and verify donor components.
- Dedicated microSD only. No eMMC/NAND flashing or changes to existing console OS.
- No hardware boot, GPU, peripheral or battery compatibility claims without tests.

[Build instructions](../../README.md) · [Upstream integration](../UPSTREAM-INTEGRATION.md) · [Installation](../INSTALL.md)
