#!/usr/bin/env python3
import importlib.util
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("validate_bsp", Path(__file__).resolve().parents[1] / "scripts" / "validate-bsp.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

class BSPTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.base = Path(self.temp.name)
        (self.base / "bootstack").mkdir()
        (self.base / "overlay/usr/lib/modules/4.9-test").mkdir(parents=True)
        (self.base / "bootstack/fixture.bin").write_bytes(b"test data only")
        (self.base / "overlay/usr/lib/modules/4.9-test/modules.dep").touch()

    def tearDown(self):
        self.temp.cleanup()

    def test_valid(self):
        module.validate(self.base)

    def test_arbitrary_os_override_rejected(self):
        (self.base / "overlay/etc").mkdir()
        with self.assertRaises(ValueError):
            module.validate(self.base)

    def test_escape_rejected(self):
        (self.base / "overlay/usr/lib/modules/4.9-test/escape").symlink_to("/etc")
        with self.assertRaises(ValueError):
            module.validate(self.base)

    def test_bootstack_symlink_rejected(self):
        (self.base / "bootstack/link").symlink_to("fixture.bin")
        with self.assertRaises(ValueError):
            module.validate(self.base)

    def test_inside_firmware_symlink(self):
        d = self.base / "overlay/usr/lib/firmware"
        d.mkdir()
        (d / "a").write_bytes(b"firmware fixture")
        (d / "b").symlink_to("a")
        module.validate(self.base)

if __name__ == "__main__":
    unittest.main(verbosity=2)
