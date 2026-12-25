#!/usr/bin/env python3
"""Verify new L4S artifacts replace the donor kernel/DTBs/modules as a unit."""
import importlib.util
import tempfile
import tarfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("assemble", Path(__file__).resolve().parents[1] / "scripts" / "assemble-l4s-bsp.py")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

def sums(directory):
    files = sorted(p for p in directory.rglob("*") if p.is_file() and p.name != "SHA256SUMS")
    (directory / "SHA256SUMS").write_text("".join(f"{mod.sha(p)}  {p.relative_to(directory).as_posix()}\n" for p in files))

class AssembleTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.base = Path(self.temp.name)
        self.donor = self.base / "donor"
        self.kernel = self.base / "kernel"
        self.initrd = self.base / "initramfs"
        self.out = self.base / "out"
        for name in ("bl31.bin", "bl33.bin", "boot.scr", "uImage", "nx-plat.dtimg", "initramfs", "modules.tar.gz", "update.tar.gz"):
            p = self.donor / "bootstack" / name
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text("donor")
        stale = self.donor / "overlay/usr/lib/modules/4.9.140-old"
        stale.mkdir(parents=True)
        (stale / "modules.dep").write_text("old")
        firmware = self.donor / "overlay/usr/lib/firmware"
        firmware.mkdir(parents=True)
        (firmware / "fixture.bin").write_text("firmware")
        (self.donor / "source.txt").write_text("donor sources")
        (self.donor / "kernel-release.txt").write_text("4.9.140-old\n")
        sums(self.donor)
        self.kernel.mkdir()
        (self.kernel / "uImage").write_text("new kernel")
        (self.kernel / "nx-plat.dtimg").write_text("new dtb")
        (self.kernel / "kernel-release.txt").write_text("4.9.140-new\n")
        (self.kernel / "source-lock.tsv").write_text("fixture")
        (self.kernel / "kernel.config").write_text("".join(f"CONFIG_{o}=y\n" for o in ("MMC", "MMC_BLOCK", "MMC_SDHCI", "MMC_SDHCI_TEGRA", "EXT4_FS", "DEVTMPFS", "BLK_DEV_INITRD", "RD_GZIP")))
        staging = self.base / "modules/4.9.140-new"
        staging.mkdir(parents=True)
        (staging / "modules.dep").write_text("fixture.ko:\n")
        (staging / "fixture.ko").write_text("module")
        with tarfile.open(self.kernel / "modules.tar.gz", "w:gz") as t:
            t.add(staging.parent, arcname="modules")
        sums(self.kernel)
        self.initrd.write_text("new initramfs")

    def tearDown(self):
        self.temp.cleanup()

    def test_matched_bsp(self):
        mod.assemble(self.donor, self.kernel, self.initrd, self.out)
        self.assertEqual((self.out / "bootstack/uImage").read_text(), "new kernel")
        self.assertEqual((self.out / "bootstack/nx-plat.dtimg").read_text(), "new dtb")
        self.assertEqual((self.out / "bootstack/initramfs").read_text(), "new initramfs")
        self.assertEqual((self.out / "bootstack/bl31.bin").read_text(), "donor")
        self.assertFalse((self.out / "bootstack/modules.tar.gz").exists())
        self.assertFalse((self.out / "bootstack/update.tar.gz").exists())
        self.assertFalse((self.out / "overlay/usr/lib/modules/4.9.140-old").exists())
        self.assertTrue((self.out / "overlay/usr/lib/modules/4.9.140-new/modules.dep").exists())
        mod.validate_sums(self.out)

    def add_kernel_firmware(self, content="firmware"):
        firmware = self.base / "firmware"
        firmware.mkdir()
        (firmware / "fixture.bin").write_text(content)
        (firmware / "kernel-only.bin").write_text("kernel firmware")
        with tarfile.open(self.kernel / "modules.tar.gz", "w:gz") as t:
            t.add(self.base / "modules", arcname="modules")
            t.add(firmware, arcname="firmware")
        sums(self.kernel)

    def test_kernel_firmware_directory_merged(self):
        self.add_kernel_firmware()
        extra = self.donor / "overlay/usr/lib/firmware/donor-only.bin"
        extra.write_text("donor firmware")
        sums(self.donor)
        mod.assemble(self.donor, self.kernel, self.initrd, self.out)
        merged = self.out / "overlay/usr/lib/firmware"
        self.assertEqual((merged / "fixture.bin").read_text(), "firmware")
        self.assertEqual((merged / "kernel-only.bin").read_text(), "kernel firmware")
        self.assertEqual((merged / "donor-only.bin").read_text(), "donor firmware")
        mod.validate_sums(self.out)

    def test_conflicting_firmware_rejected(self):
        self.add_kernel_firmware("different contents")
        with self.assertRaisesRegex(ValueError, "conflicting firmware entry"):
            mod.assemble(self.donor, self.kernel, self.initrd, self.out)
        self.assertEqual((self.out / "overlay/usr/lib/firmware/fixture.bin").read_text(), "different contents")

    def test_firmware_destination_symlink_rejected(self):
        source = self.donor / "overlay/usr/lib/firmware"
        target = self.base / "target"
        target.symlink_to(source, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "invalid firmware destination"):
            mod.merge_firmware(source, target)

    def test_missing_builtin_storage_rejected(self):
        (self.kernel / "kernel.config").write_text("CONFIG_MMC=m\n")
        sums(self.kernel)
        with self.assertRaisesRegex(ValueError, "MMC must be built in"):
            mod.assemble(self.donor, self.kernel, self.initrd, self.out)

    def test_tampered_kernel_rejected(self):
        (self.kernel / "uImage").write_text("tampered")
        with self.assertRaises(Exception):
            mod.assemble(self.donor, self.kernel, self.initrd, self.out)

if __name__ == "__main__":
    unittest.main(verbosity=2)
