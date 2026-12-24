"""Exercise the extracted candidate with synthetic notes and no SDK bundle."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'scripts/package_cli.py'
DART = os.environ.get('DART', 'dart')
PREFIX = 'caderno-offline-0.1.0/'
FILES = {'bin/main.dart', 'bin/notebook.dart', 'bin/notebook_test.dart',
         'README.md', 'pubspec.yaml', 'SHA256SUMS'}


class CandidateTests(unittest.TestCase):
    def test_reproducible_package_and_restore(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            a, b = root / 'a.zip', root / 'b.zip'
            for dest in (a, b):
                result = subprocess.run([sys.executable, str(SCRIPT), str(dest)],
                                        capture_output=True, timeout=30)
                self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(a.read_bytes(), b.read_bytes())
            old = a.read_bytes()
            result = subprocess.run([sys.executable, str(SCRIPT), str(a)],
                                    capture_output=True, timeout=30)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(a.read_bytes(), old)
            with zipfile.ZipFile(a) as archive:
                self.assertEqual(set(archive.namelist()), {PREFIX + f for f in FILES})
                self.assertIsNone(archive.testzip())
                archive.extractall(root / 'clean')
            app = root / 'clean' / PREFIX
            for line in (app / 'SHA256SUMS').read_text().splitlines():
                digest, name = line.split('  ', 1)
                self.assertEqual(hashlib.sha256((app / name).read_bytes()).hexdigest(), digest)

            notes, restored = root / 'notes', root / 'restored'
            notes.mkdir()
            restored.mkdir()
            source = root / 'source.md'
            original = b'\xef\xbb\xbf# Aula ficticia\r\nConteudo #estudo'
            source.write_bytes(original)

            def run(*args):
                result = subprocess.run([DART, 'run', 'bin/main.dart', *map(str, args)],
                                        cwd=app, capture_output=True, timeout=30)
                self.assertEqual(result.returncode, 0, result.stderr)
                return result.stdout

            run('--notes-create', notes, 'aula', source)
            listing = json.loads(run('--notes-search', notes, 'conteudo', '--metadata-only'))
            self.assertEqual(listing[0]['id'], 'aula')
            self.assertNotIn('content', listing[0])
            backup = root / 'backup.json'
            backup.write_bytes(run('--notes-export', notes))
            preview = json.loads(run('--notes-import-preview', restored, backup))
            self.assertTrue(preview['can_import'])
            run('--notes-import', restored, backup)
            self.assertEqual(run('--notes-read', restored, 'aula', '--markdown'), original)
            self.assertEqual(source.read_bytes(), original)
            self.assertEqual((notes / 'aula.md').read_bytes(), original)


if __name__ == '__main__':
    unittest.main()
