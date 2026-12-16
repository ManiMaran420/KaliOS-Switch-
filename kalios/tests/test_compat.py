import importlib.util
import tempfile
import unittest
from pathlib import Path
spec = importlib.util.spec_from_file_location("compat", Path(__file__).resolve().parents[1] / "scripts/check-kernel-compat.py")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

class CompatTests(unittest.TestCase):
    def test_legacy_requires_review(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / "packages.tsv"
            p.write_text("systemd\t262.2-1\tarm64\n")
            self.assertEqual(mod.baseline("4.9.140-l4t", p), (262, True))
            self.assertEqual(mod.baseline("6.12.1", p), (262, False))

    def test_missing_manifest_entry_fails(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / "packages.tsv"
            p.write_text("bash\t5.3\tarm64\n")
            with self.assertRaises(ValueError):
                mod.baseline("4.9.140-l4t", p)

if __name__ == "__main__":
    unittest.main(verbosity=2)
