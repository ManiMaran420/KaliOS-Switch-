#!/usr/bin/env python3
"""Exercise the data-only BSP extraction contract with synthetic fixtures."""
import hashlib
import importlib.util
import tempfile
import tarfile
import shutil
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("prepare", Path(__file__).resolve().parents[1] / "scripts" / "prepare-upstream-bsp.py")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

class PrepareTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.base = Path(self.temp.name)
        self.download = self.base / "download"
        self.output = self.base / "candidate"
        self.lock = self.base / "lock.tsv"
        self.directory = self.download / "extracted/switch-bsp/opt/switchroot/bootstack"
        self.directory.mkdir(parents=True)
        for name in mod.REQUIRED:
            (self.directory / name).write_bytes(b"fixture only")
        self.mods = self.download / "extracted/switch-bsp/lib/modules/4.9.140-fixture"
        self.mods.mkdir(parents=True)
        (self.mods / "modules.dep").write_text("fixture.ko:\n")
        (self.mods / "fixture.ko").write_bytes(b"fixture only")
        (self.download / "extracted/nvidia-l4t-firmware/lib/firmware").mkdir(parents=True)
        (self.download / "debs").mkdir()
        rows = []
        for name in ("switch-bsp", "nvidia-l4t-firmware"):
            path = self.download / "debs" / (name + ".deb")
            path.write_bytes(b"fake fixture package" + name.encode())
            rows.append(f"{name}\t1\t{hashlib.sha256(path.read_bytes()).hexdigest()}\tfixture\n")
        self.lock.write_text("".join(rows))

    def tearDown(self):
        self.temp.cleanup()

    def test_candidate(self):
        mod.prepare(self.download, self.output, self.lock)
        self.assertEqual((self.output / "kernel-release.txt").read_text(), "4.9.140-fixture\n")
        self.assertTrue((self.output / "overlay/usr/lib/modules/4.9.140-fixture/fixture.ko").is_file())
        self.assertTrue((self.output / "SHA256SUMS").is_file())

    def test_missing_bootstack_asset(self):
        (self.directory / "uImage").unlink()
        with self.assertRaises(ValueError):
            mod.prepare(self.download, self.output, self.lock)

    def test_ambiguous_release(self):
        other = self.mods.parent / "4.9.140-second"
        other.mkdir()
        (other / "modules.dep").touch()
        with self.assertRaises(ValueError):
            mod.prepare(self.download, self.output, self.lock)

    def test_sibling_module_archive(self):
        archive = self.directory.parent / "modules.tar.gz"
        with tarfile.open(archive, "w:gz") as t:
            t.add(self.mods, arcname="lib/modules/4.9.140-fixture")
        shutil.rmtree(self.mods)
        mod.prepare(self.download, self.output, self.lock)
        self.assertTrue((self.output / "overlay/usr/lib/modules/4.9.140-fixture/fixture.ko").is_file())

    def test_package_digest(self):
        (self.download / "debs/switch-bsp.deb").write_bytes(b"modified")
        with self.assertRaises(ValueError):
            mod.prepare(self.download, self.output, self.lock)

if __name__ == "__main__":
    unittest.main(verbosity=2)
