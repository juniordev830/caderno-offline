"""Time serial synthetic note queries; not a latency guarantee."""
import json
import os
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
DART = os.environ.get('DART', 'dart')


def main():
    with tempfile.TemporaryDirectory() as temp:
        folder = Path(temp)
        previous = 0
        for count in (100, 1000, 5000):
            for i in range(previous, count):
                (folder / f'note-{i:05}.md').write_text(
                    '# Exemplo fictício\nPalavra de teste #estudo\n', encoding='utf-8')
            previous = count
            samples = []
            for i in range(7):
                start = time.perf_counter()
                result = subprocess.run(
                    [DART, 'run', 'bin/main.dart', '--notes-search', str(folder),
                     'palavra', '--limit', '20', '--metadata-only'],
                    cwd=ROOT, capture_output=True, check=True, timeout=60)
                elapsed = (time.perf_counter() - start) * 1000
                page = json.loads(result.stdout)
                if len(page) != 20 or any('content' in note for note in page):
                    raise ValueError('Página de consulta inesperada')
                if i >= 2:
                    samples.append(elapsed)
            print(json.dumps({'notes': count, 'samples': len(samples),
                              'median_ms': round(statistics.median(samples), 2),
                              'max_ms': round(max(samples), 2)}), flush=True)


if __name__ == '__main__':
    main()
