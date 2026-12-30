"""Exercise the packaged installer locally, without connecting to a tablet."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(os.name == "posix", "uses a local POSIX shell in place of SSH")
class InstallerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        name = subprocess.check_output([sys.executable, ROOT / "tools/package.py"], text=True).strip()
        cls.archive = ROOT / "dist" / name

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        with ZipFile(self.archive) as archive:
            archive.extractall(self.root)
        self.ko = self.root / "Reader's folder"
        self.plugins = self.ko / "plugins"
        self.plugins.mkdir(parents=True)
        (self.ko / "reader.lua").touch()
        self.dest = self.plugins / "inkseed.koplugin"
        self.source = self.root / self.dest.name
        # Run the actual remote command with the actual tar stream.
        self.executable("ssh", """
[ "$4" = root@10.11.99.1 ] || exit 255
exec sh -c "$5"
""")

    def executable(self, name, script):
        path = self.root / name
        path.write_text("#!/bin/sh\n" + script)
        path.chmod(0o755)

    def install(self, *args, success=True):
        result = subprocess.run(
            [sys.executable, self.root / "install.py", "--koreader-dir", self.ko, *args],
            env=dict(os.environ, PATH=str(self.root) + os.pathsep + os.environ["PATH"]),
            capture_output=True, text=True,
        )
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result.stderr

    def test_install_and_update(self):
        expected = {p.name: p.read_bytes() for p in self.source.iterdir()}
        (self.source / "private.txt").write_text("local only")
        self.install()
        self.assertEqual({p.name: p.read_bytes() for p in self.dest.iterdir()}, expected)
        (self.dest / "main.lua").write_text("old")
        self.assertIn("--update", self.install(success=False))
        self.install("--update")
        backup, = self.plugins.glob(".inkseed-backup.*")
        self.assertEqual((backup / "plugin/main.lua").read_text(), "old")
        self.assertEqual((self.dest / "main.lua").read_bytes(), expected["main.lua"])

    def test_restore_if_final_move_fails(self):
        self.install()
        (self.dest / "main.lua").write_text("old")
        self.executable("mv", """
case "$1" in */stage) exit 1 ;; esac
exec /bin/mv "$@"
""")
        self.install("--update", success=False)
        self.assertEqual((self.dest / "main.lua").read_text(), "old")
        self.assertFalse((self.plugins / ".inkseed-install-lock").exists())

    def test_refuse_unknown_directory(self):
        self.dest.mkdir()
        (self.dest / "keep").touch()
        self.assertIn("unrecognized", self.install("--update", success=False))
        self.assertEqual(list(self.dest.iterdir()), [self.dest / "keep"])

    def test_existing_lock_is_left_alone(self):
        lock = self.plugins / ".inkseed-install-lock"
        lock.mkdir()
        (lock / "stage").mkdir()
        self.assertIn("Cannot lock", self.install(success=False))
        self.assertTrue((lock / "stage").is_dir())
        self.assertFalse(self.dest.exists())

    def test_refuse_linked_plugin(self):
        self.dest.symlink_to(self.source)
        self.assertIn("unrecognized", self.install("--update", success=False))
        self.assertTrue(self.dest.is_symlink())

    def test_incomplete_upload(self):
        self.executable("tar", 'command -p tar "$@" || exit 1\n: > "$4/main.lua"\n')
        self.assertIn("Incomplete upload", self.install(success=False))
        self.assertEqual(list(self.plugins.iterdir()), [])

    def test_missing_local_file(self):
        (self.source / "main.lua").unlink()
        self.assertIn("main.lua", self.install(success=False))
        self.assertEqual(list(self.plugins.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
