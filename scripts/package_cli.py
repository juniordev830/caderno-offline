"""Build a deterministic local source candidate (no network/SDK/user data)."""
import argparse
import hashlib
import os
import stat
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


def fingerprint(info):
    return (info.st_dev, info.st_ino, info.st_mode, info.st_nlink,
            info.st_size, info.st_mtime_ns, info.st_ctime_ns)


def read_source(source):
    before = source.lstat()
    if source.resolve(strict=True) != source or not stat.S_ISREG(before.st_mode) or before.st_nlink != 1:
        raise ValueError('Origem não regular ou com links físicos')
    flags = os.O_RDONLY | getattr(os, 'O_BINARY', 0)
    flags |= getattr(os, 'O_NOFOLLOW', 0) | getattr(os, 'O_NONBLOCK', 0)
    with os.fdopen(os.open(source, flags), 'rb') as stream:
        opened = os.fstat(stream.fileno())
        if fingerprint(before) != fingerprint(opened):
            raise ValueError('Origem alterada durante leitura')
        data = stream.read()
        after = os.fstat(stream.fileno())
        current = source.lstat()
        if (len(data) != opened.st_size or fingerprint(opened) != fingerprint(after)
                or fingerprint(after) != fingerprint(current)
                or source.resolve(strict=True) != source):
            raise ValueError('Origem alterada durante leitura')
        return data


def build(destination):
    entries = {}
    for name, relative in FILES.items():
        source = ROOT / relative
        entries[name] = read_source(source)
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
