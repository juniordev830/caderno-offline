"""Exercise the extracted candidate with synthetic notes and no SDK bundle."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'scripts/package_cli.py'
DART = os.environ.get('DART', 'dart')
PREFIX = 'caderno-offline-0.1.0/'
FILES = {'bin/main.dart', 'bin/notebook.dart', 'bin/notebook_test.dart',
         'README.md', 'pubspec.yaml', 'SHA256SUMS'}


spec = importlib.util.spec_from_file_location('package_cli', SCRIPT)
package_cli = importlib.util.module_from_spec(spec)
spec.loader.exec_module(package_cli)


class CandidateTests(unittest.TestCase):
    def test_refuses_hardlinked_source(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            source = root / 'source.dart'
            other = root / 'private-fixture.txt'
            other.write_bytes(b'fictitious private fixture')
            os.link(other, source)
            destination = root / 'candidate.zip'
            with patch.object(package_cli, 'ROOT', root), patch.object(
                    package_cli, 'FILES', {'source.dart': source.name}):
                with self.assertRaises(ValueError):
                    package_cli.build(destination)
            self.assertFalse(destination.exists())
            self.assertEqual(other.read_bytes(), b'fictitious private fixture')

    @unittest.skipUnless(os.name == 'posix', 'POSIX source replacement')
    def test_refuses_detectable_source_changes(self):
        for operation in ('append', 'replace'):
            with self.subTest(operation=operation), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp).resolve()
                source = root / 'source.dart'
                source.write_bytes(b'fictitious source')
                destination = root / 'candidate.zip'
                before = source.stat()
                real_fstat = os.fstat
                changed = False

                def change_after_open(fd):
                    nonlocal changed
                    result = real_fstat(fd)
                    if not changed and os.path.samestat(result, before):
                        changed = True
                        if operation == 'append':
                            with source.open('ab') as stream:
                                stream.write(b' changed')
                        else:
                            replacement = root / 'replacement'
                            replacement.write_bytes(b'fictitious replacement')
                            replacement.replace(source)
                    return result

                with patch.object(package_cli, 'ROOT', root), patch.object(
                        package_cli, 'FILES', {'source.dart': source.name}), patch.object(
                        package_cli.os,
                        'fstat', side_effect=change_after_open):
                    with self.assertRaises(ValueError):
                        package_cli.build(destination)
                self.assertTrue(changed)
                self.assertFalse(destination.exists())

    def test_bounds_source_size(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            source = root / 'source.dart'
            destination = root / 'candidate.zip'
            with patch.object(package_cli, 'ROOT', root), patch.object(
                    package_cli, 'FILES', {'source.dart': source.name}):
                source.write_bytes(b'x' * 2_000_000)
                package_cli.build(destination)
                self.assertTrue(destination.exists())
                destination.unlink()
                source.write_bytes(b'x' * 2_000_001)
                with self.assertRaises(ValueError):
                    package_cli.build(destination)
                self.assertFalse(destination.exists())

    def test_refuses_change_to_already_read_source(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            first, second = root / 'first.dart', root / 'second.dart'
            first.write_bytes(b'first')
            second.write_bytes(b'second')
            destination = root / 'candidate.zip'
            real_read = package_cli.read_source

            def mutate(source):
                data = real_read(source)
                if source == second:
                    first.write_bytes(b'changed after first read')
                return data

            with patch.object(package_cli, 'ROOT', root), patch.object(
                    package_cli, 'FILES', {'first.dart': first.name,
                                          'second.dart': second.name}), patch.object(
                    package_cli, 'read_source', side_effect=mutate):
                with self.assertRaises(ValueError):
                    package_cli.build(destination)
            self.assertFalse(destination.exists())
            self.assertEqual(first.read_bytes(), b'changed after first read')
            self.assertEqual(set(root.iterdir()), {first, second})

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
            self.assertEqual(set(root.iterdir()), {a, b})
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

            created = json.loads(run('--notes-create', notes, 'aula', source, '--metadata-only'))
            self.assertEqual(created['id'], 'aula')
            self.assertNotIn('content', created)
            listing = json.loads(run('--notes-search', notes, 'conteudo', '--metadata-only'))
            self.assertEqual(listing[0]['id'], 'aula')
            self.assertNotIn('content', listing[0])
            self.assertEqual(json.loads(run('--notes-search', notes, 'conteudo', '--tag', 'estudo', '--count-only')), {'matches': 1})
            self.assertEqual(json.loads(run('--notes-tag', notes, 'ausente', '--count-only')), {'matches': 0})
            backlink = notes / 'fonte.md'
            backlink_bytes = b'# Ficticia [[aula]] [[aula]]'
            backlink.write_bytes(backlink_bytes)
            self.assertEqual(json.loads(run('--notes-backlinks', notes, 'aula', '--count-only')),
                             {'matches': 1})
            self.assertEqual(json.loads(run('--notes-link-overview', notes)),
                             {'notes': 2, 'linkedNotes': 2, 'isolatedNotes': 0,
                              'existingLinks': 1, 'selfLinks': 0, 'missingLinks': 0})
            self.assertEqual(backlink.read_bytes(), backlink_bytes)
            self.assertEqual((notes / 'aula.md').read_bytes(), original)
            backlink.unlink()
            summary = json.loads(run('--notes-stats', notes, '--summary-only'))
            self.assertEqual(summary, {'notes': 1, 'bytes': len(original),
                                       'distinctTags': 1, 'notesWithTags': 1})
            self.assertNotIn('estudo', json.dumps(summary))
            backup = root / 'backup.json'
            backup.write_bytes(run('--notes-export', notes))
            preview = json.loads(run('--notes-import-preview', restored, backup))
            self.assertTrue(preview['can_import'])
            run('--notes-import', restored, backup)
            self.assertEqual(run('--notes-read', restored, 'aula', '--markdown'), original)
            self.assertEqual(source.read_bytes(), original)
            self.assertEqual((notes / 'aula.md').read_bytes(), original)

            # Build the extracted source and launch independent processes;
            # a single winner may create an ID, never overwrite another.
            binary = root / ('caderno.exe' if os.name == 'nt' else 'caderno')
            compilation = subprocess.run(
                [DART, 'compile', 'exe', 'bin/main.dart', '-o', str(binary)],
                cwd=app, capture_output=True, timeout=120)
            self.assertEqual(compilation.returncode, 0, compilation.stderr)
            def update(*flags):
                return subprocess.run(
                    [str(binary), '--notes-update', str(restored), 'aula',
                     str(source), *flags], capture_output=True, timeout=10)

            updated_bytes = original + b'\r\nCorpo ficticio reservado'
            source.write_bytes(updated_bytes)
            unknown = update('--metadata-only', '--metadata-only')
            self.assertEqual(unknown.returncode, 2, unknown.stderr)
            self.assertEqual(unknown.stdout, b'')
            self.assertEqual((restored / 'aula.md').read_bytes(), original)
            private = update('--metadata-only')
            self.assertEqual(private.returncode, 0, private.stderr)
            self.assertEqual(set(json.loads(private.stdout)),
                             {'id', 'title', 'tags', 'modified_at'})
            self.assertNotIn(b'Corpo ficticio reservado', private.stdout)
            self.assertEqual((restored / 'aula.md').read_bytes(), updated_bytes)
            source.write_bytes(original)
            standard = update()
            self.assertEqual(standard.returncode, 0, standard.stderr)
            self.assertEqual(json.loads(standard.stdout)['content'],
                             original.decode('utf-8-sig'))
            self.assertEqual((restored / 'aula.md').read_bytes(), original)
            if sys.platform.startswith(('linux', 'darwin')):
                self.assertEqual((restored / 'aula.md').stat().st_mode & 0o777, 0o600)
                # No chmod available: the earlier note must survive without
                # emitting private temporary paths or leaving staging files.
                failed = subprocess.run(
                    [str(binary), '--notes-update', str(restored), 'aula', str(source)],
                    env={**os.environ, 'PATH': str(root / 'missing-tools')},
                    capture_output=True, timeout=10)
                self.assertEqual(failed.returncode, 2, failed.stderr)
                self.assertEqual(failed.stdout, b'')
                self.assertNotIn(str(root).encode(), failed.stderr)
                self.assertEqual((restored / 'aula.md').read_bytes(), original)
                self.assertEqual({p.name for p in restored.iterdir()}, {'aula.md'})
            # Explicit source files must be regular and must not reveal paths.
            if os.name == 'posix':
                pipe = root / 'synthetic-private-pipe'
                os.mkfifo(pipe)
                for command in (
                    ['--notes-create', str(restored), 'novel', str(pipe)],
                    ['--notes-update', str(restored), 'aula', str(pipe)],
                    ['--notes-import-preview', str(restored), str(pipe)],
                    ['--notes-import', str(restored), str(pipe)],
                ):
                    rejected = subprocess.run(
                        [str(binary), *command], capture_output=True, timeout=3)
                    self.assertEqual(rejected.returncode, 2, rejected.stderr)
                    self.assertEqual(rejected.stdout, b'')
                    self.assertNotIn(str(root).encode(), rejected.stderr)
                    self.assertEqual((restored / 'aula.md').read_bytes(), original)
                    self.assertEqual({p.name for p in restored.iterdir()}, {'aula.md'})

            # Permission diagnostics must not reveal local note paths.
            # Root can read mode-000 files, so this denial is meaningful only
            # on a regular Linux account (including the CI runner).
            if sys.platform.startswith('linux') and os.geteuid() != 0:
                private_note = restored / 'PRIVATE-FIXTURE.md'
                private_note.write_bytes(b'# Synthetic private note')
                private_note.chmod(0)
                try:
                    for args in (
                        ['--notes-read', str(restored), 'PRIVATE-FIXTURE'],
                        ['--notes-list', str(restored)],
                        ['--notes-export', str(restored)],
                    ):
                        denied = subprocess.run(
                            [str(binary), *args], capture_output=True, timeout=10)
                        self.assertEqual(denied.returncode, 2, denied.stderr)
                        self.assertEqual(denied.stdout, b'')
                        self.assertIn(b'Falha de acesso ao sistema de arquivos', denied.stderr)
                        self.assertNotIn(b'PRIVATE-FIXTURE', denied.stderr)
                        self.assertNotIn(str(root).encode(), denied.stderr)
                finally:
                    private_note.chmod(0o600)
                self.assertEqual(private_note.read_bytes(), b'# Synthetic private note')
                self.assertEqual((restored / 'aula.md').read_bytes(), original)
                private_note.unlink()

            # Reject ambiguous field names even when escaped aliases decode
            # to the same key. Both preview and AOT import must leave notes intact.
            ambiguous = root / 'ambiguous.json'
            content = (b'{"version":1,"notes":[{"id":"new",'
                       b'"content":"PRIVATE-FIXTURE","\\u0063ontent":"other"}]}')
            ambiguous.write_bytes(content)
            for command in ('--notes-import-preview', '--notes-import'):
                rejected = subprocess.run(
                    [str(binary), command, str(restored), str(ambiguous)],
                    capture_output=True, timeout=10)
                self.assertEqual(rejected.returncode, 2, rejected.stderr)
                self.assertEqual(rejected.stdout, b'')
                self.assertNotIn(b'PRIVATE-FIXTURE', rejected.stderr)
                self.assertIn(b'campo repetido', rejected.stderr)
                self.assertEqual(ambiguous.read_bytes(), content)
                self.assertEqual((restored / 'aula.md').read_bytes(), original)
                self.assertEqual({p.name for p in restored.iterdir()}, {'aula.md'})

            # Reject oversized input before decoding or mutating notes,
            # including the compiled executable and both import modes.
            large_backup = root / 'synthetic-private-large.json'
            large_backup.write_bytes(b'{"version":1,"notes":[]}' + b' ' * 16000000)
            for command in ('--notes-import-preview', '--notes-import'):
                rejected = subprocess.run(
                    [str(binary), command, str(restored), str(large_backup)],
                    capture_output=True, timeout=10)
                self.assertEqual(rejected.returncode, 2, rejected.stderr)
                self.assertEqual(rejected.stdout, b'')
                self.assertIn(b'16 MB', rejected.stderr)
                self.assertNotIn(str(root).encode(), rejected.stderr)
                self.assertEqual((restored / 'aula.md').read_bytes(), original)
                self.assertEqual({p.name for p in restored.iterdir()}, {'aula.md'})
            # Escaped JSON grows beyond the ceiling even with small notes.
            large_notes = root / 'large-notes'
            large_notes.mkdir()
            for i in range(3):
                (large_notes / f'note-{i}.md').write_bytes(b'\x01' * 1000000)
            rejected = subprocess.run([str(binary), '--notes-export', str(large_notes)],
                                      capture_output=True, timeout=10)
            self.assertEqual(rejected.returncode, 2, rejected.stderr)
            self.assertEqual(rejected.stdout, b'')
            self.assertIn(b'16 MB', rejected.stderr)
            self.assertTrue(all(p.read_bytes() == b'\x01' * 1000000
                                for p in large_notes.iterdir()))

            # Recover a selection without copying private/unreadable notes or
            # moving files out of a notebook whose whole backup is too large.
            selection = root / 'selection'
            selection.mkdir()
            selected = root / 'selected.json'
            (large_notes / 'z.md').write_bytes(original)
            (large_notes / 'a.md').write_bytes(b'# Selected')
            (large_notes / 'bad.md').write_bytes(b'\xff')
            original_files = {p.name: p.read_bytes() for p in large_notes.iterdir()}
            def select(*ids):
                return subprocess.run(
                    [str(binary), '--notes-export-selected', str(large_notes), *ids],
                    capture_output=True, timeout=10)
            result = select('z', 'a')
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(result.stdout), {'version': 1, 'notes': [
                {'id': 'a', 'content': '# Selected'},
                {'id': 'z', 'content': original.decode('utf-8')},
            ]})
            self.assertEqual(select('a', 'z').stdout, result.stdout)
            selected.write_bytes(result.stdout)
            run('--notes-import', selection, selected)
            self.assertEqual({p.name: p.read_bytes() for p in selection.iterdir()},
                             {'a.md': b'# Selected', 'z.md': original})
            for invalid in ([], ['a', 'a'], ['a', 'missing'], ['a', '../x'],
                            ['a', '--limit'], ['a', 'bad'], ['A'],
                            ['note-0', 'note-1', 'note-2']):
                rejected = select(*invalid)
                self.assertEqual(rejected.returncode, 2, rejected.stderr)
                self.assertEqual(rejected.stdout, b'')
            self.assertEqual({p.name: p.read_bytes() for p in large_notes.iterdir()},
                             original_files)

            # A backlink report may be shared without the source note bodies.
            (restored / 'reference.md').write_bytes(b'# Fictitious title\n[[aula]] PRIVATE-FIXTURE')
            result = subprocess.run([str(binary), '--notes-backlinks', str(restored),
                                     'aula', '--limit', '1', '--metadata-only'],
                                    capture_output=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stderr)
            report = json.loads(result.stdout)
            self.assertEqual(len(report), 1)
            self.assertEqual(report[0]['id'], 'reference')
            self.assertNotIn('content', report[0])
            self.assertNotIn(b'PRIVATE-FIXTURE', result.stdout)
            self.assertEqual((restored / 'reference.md').read_bytes(),
                             b'# Fictitious title\n[[aula]] PRIVATE-FIXTURE')

            concurrent = root / 'concurrent'
            concurrent.mkdir()
            processes = []
            inputs = []
            try:
                for i in range(20):
                    path = root / f'source-{i}.md'
                    payload = f'# Origem {i}\n'.encode() + b'x' * 990000
                    path.write_bytes(payload)
                    inputs.append(payload)
                    processes.append(subprocess.Popen(
                        [str(binary), '--notes-create', str(concurrent), 'same', str(path)],
                        stdout=subprocess.DEVNULL, stderr=subprocess.PIPE))
                results = [(proc.communicate(timeout=30)[1], proc.returncode)
                           for proc in processes]
            finally:
                for proc in processes:
                    if proc.poll() is None:
                        proc.kill()
                        proc.wait()
            winners = [i for i, (_, status) in enumerate(results) if status == 0]
            self.assertEqual(len(winners), 1, results)
            self.assertTrue(all(status in (0, 2) for _, status in results), results)
            self.assertEqual((concurrent / 'same.md').read_bytes(), inputs[winners[0]])
            self.assertEqual({p.name for p in concurrent.iterdir()}, {'same.md'})

            # Existing marker means another writer (or an interrupted writer).
            # It must not be removed by a failed competitor, even when empty.
            marker = concurrent / '.caderno-offline.lock'
            marker.touch(exist_ok=False)
            failure = subprocess.run(
                [str(binary), '--notes-update', str(concurrent), 'same', str(source)],
                capture_output=True, timeout=30)
            self.assertEqual(failure.returncode, 2)
            self.assertTrue(marker.exists())
            self.assertEqual((concurrent / 'same.md').read_bytes(), inputs[winners[0]])
            marker.unlink()
            success = subprocess.run(
                [str(binary), '--notes-update', str(concurrent), 'same', str(source)],
                capture_output=True, timeout=30)
            self.assertEqual(success.returncode, 0, success.stderr)
            self.assertEqual((concurrent / 'same.md').read_bytes(), original)
            self.assertEqual({p.name for p in concurrent.iterdir()}, {'same.md'})


if __name__ == '__main__':
    unittest.main()
