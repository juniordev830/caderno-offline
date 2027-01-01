"""Build a deterministic local source candidate (no network/SDK/user data)."""
import argparse
import hashlib
import os
import stat
import tempfile
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PREFIX = 'caderno-offline-0.1.0/'
MAX_SOURCE_BYTES = 2_000_000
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


def inspect_source(source):
    before = source.lstat()
    if source.resolve(strict=True) != source or not stat.S_ISREG(before.st_mode) or before.st_nlink != 1:
        raise ValueError('Origem não regular ou com links físicos')
    if before.st_size > MAX_SOURCE_BYTES:
        raise ValueError('Origem excede limite')
    return before


def read_source(source):
    before = inspect_source(source)
    flags = os.O_RDONLY | getattr(os, 'O_BINARY', 0)
    flags |= getattr(os, 'O_NOFOLLOW', 0) | getattr(os, 'O_NONBLOCK', 0)
    with os.fdopen(os.open(source, flags), 'rb') as stream:
        opened = os.fstat(stream.fileno())
        if fingerprint(before) != fingerprint(opened):
            raise ValueError('Origem alterada durante leitura')
        data = stream.read(MAX_SOURCE_BYTES + 1)
        after = os.fstat(stream.fileno())
        current = source.lstat()
        if (len(data) > MAX_SOURCE_BYTES or len(data) != opened.st_size or fingerprint(opened) != fingerprint(after)
                or fingerprint(after) != fingerprint(current)
                or source.resolve(strict=True) != source):
            raise ValueError('Origem alterada durante leitura')
        return data


def build(destination):
    sources = {name: ROOT / relative for name, relative in FILES.items()}
    initial = {name: fingerprint(inspect_source(source))
               for name, source in sources.items()}
    entries = {}
    for name, source in sources.items():
        entries[name] = read_source(source)
    entries['SHA256SUMS'] = ''.join(
        f'{hashlib.sha256(data).hexdigest()}  {name}\n'
        for name, data in sorted(entries.items())).encode('utf-8')

    # Caller must use a trusted private destination parent. The temporary
    # ZIP stays private until validation; exclusive publication preserves
    # an existing destination even if another process created it.
    fd, temporary = tempfile.mkstemp(prefix='.caderno-package-', dir=destination.parent)
    try:
        with os.fdopen(fd, 'wb') as output:
            with zipfile.ZipFile(output, 'w', compression=zipfile.ZIP_STORED) as archive:
                for name, data in sorted(entries.items()):
                    info = zipfile.ZipInfo(PREFIX + name, (1980, 1, 1, 0, 0, 0))
                    info.create_system = 3
                    info.external_attr = 0o100644 << 16
                    archive.writestr(info, data)
        for name, source in sources.items():
            if fingerprint(inspect_source(source)) != initial[name]:
                raise ValueError('Conjunto de fontes alterado durante montagem')
        os.link(temporary, destination)
    finally:
        os.unlink(temporary)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('destination', type=Path)
    try:
        build(parser.parse_args().destination)
    except (OSError, ValueError):
        parser.exit(2, 'Pacote recusado: confira origem e destino novo.\n')
