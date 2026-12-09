import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from archive_inventory import inventory

class InventoryTests(unittest.TestCase):
    def test_duplicate_bytes_and_private_names(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)/"source"
            root.mkdir()
            (root/"board-private.json").write_bytes(b"fixture")
            (root/"duplicate.bin").write_bytes(b"fixture")
            (root/"other.bin").write_bytes(b"other")
            manifest,summary=inventory(root)
            self.assertEqual(summary["file_count"],3)
            self.assertEqual(summary["unique_blob_count"],2)
            self.assertEqual(summary["duplicate_content_references"],1)
            self.assertEqual(summary["total_bytes"],19)
            self.assertEqual(summary["unique_blob_bytes"],12)
            self.assertTrue(summary["complete_scan"])
            self.assertFalse(summary["board_completeness_verified"])
            self.assertNotIn("board-private.json",json.dumps(summary))
            self.assertEqual(manifest["files"][0]["sha256"],hashlib.sha256(b"fixture").hexdigest())

    def test_output_boundary_and_no_overwrite(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)/"source"
            root.mkdir()
            data=root/"original.txt"
            data.write_bytes(b"preserved")
            script=Path(__file__).with_name("archive_inventory.py")
            def run(out):
                return subprocess.run([sys.executable,str(script),"--source",str(root),"--output",str(out)],capture_output=True,text=True)
            self.assertNotEqual(run(root/"inside").returncode,0)
            self.assertFalse((root/"inside").exists())
            output=Path(tmp)/"reports"
            self.assertEqual(run(output).returncode,0)
            private=(output/"PRIVATE-file-inventory.json").read_bytes()
            summary=json.loads((output/"SHARE-inventory-summary.json").read_text())
            self.assertEqual(summary["manifest_sha256"],hashlib.sha256(private).hexdigest())
            self.assertNotIn("original.txt",json.dumps(summary))
            self.assertNotEqual(run(output).returncode,0)
            self.assertEqual(data.read_bytes(),b"preserved")

    def test_symlinks_are_not_followed(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)/"source"
            root.mkdir()
            external=Path(tmp)/"external.txt"
            external.write_bytes(b"private outside file")
            try:
                (root/"link").symlink_to(external)
            except (OSError, NotImplementedError):
                self.skipTest("symlinks not available")
            _,summary=inventory(root)
            self.assertEqual(summary["file_count"],0)
            self.assertEqual(summary["exception_count"],1)
            self.assertFalse(summary["complete_scan"])

if __name__=="__main__":
    unittest.main()
