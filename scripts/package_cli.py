"""Build a deterministic local source candidate (no network/SDK/user data)."""
import argparse
import hashlib
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PREFIX = 'caderno-offline-0.1.0/'
FILES = {
    'bin/main.dart': 'bin/main.dart',
    'bin/notebook.dart': 'bin/notebook.dart',
    'bin/notebook_test.dart': 'bin/notebook_test.dart',
    'pubspec.yaml': 'pubspec.yaml',
    'README.md': 'docs/USO_CANDIDATO.md',
}


def build(destination):
    entries = {}
    for name, relative in FILES.items():
        source = ROOT / relative
        if source.resolve(strict=True) != source or not source.is_file():
            raise ValueError('Origem não regular')
        entries[name] = source.read_bytes()
    entries['SHA256SUMS'] = ''.join(
        f'{hashlib.sha256(data).hexdigest()}  {name}\n'
        for name, data in sorted(entries.items())).encode('utf-8')
    # Caller must use a trusted private destination parent.
    with destination.open('xb') as output:
        try:
            with zipfile.ZipFile(output, 'w', compression=zipfile.ZIP_STORED) as archive:
                for name, data in sorted(entries.items()):
                    info = zipfile.ZipInfo(PREFIX + name, (1980, 1, 1, 0, 0, 0))
                    info.create_system = 3
                    info.external_attr = 0o100644 << 16
                    archive.writestr(info, data)
        except BaseException:
            destination.unlink()
            raise


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('destination', type=Path)
    try:
        build(parser.parse_args().destination)
    except (OSError, ValueError):
        parser.exit(2, 'Pacote recusado: confira origem e destino novo.\n')
