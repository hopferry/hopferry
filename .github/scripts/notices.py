"""Collect license texts from sources verified against the Rust lockfile."""
import hashlib
import io
import pathlib
import tarfile
import tomllib
import urllib.request

licenses = {}
for package in tomllib.loads(pathlib.Path('core/Cargo.lock').read_text())['package']:
    if 'checksum' not in package:
        continue
    name = package['name']
    folder = name + '-' + package['version']
    archive = folder + '.crate'
    local = next(pathlib.Path.home().glob('.cargo/registry/cache/*/' + archive), None)
    if local:
        blob = local.read_bytes()
    else:
        with urllib.request.urlopen(f'https://static.crates.io/crates/{name}/{archive}',timeout=30) as src:
            blob = src.read()
    if hashlib.sha256(blob).hexdigest() != package['checksum']:
        raise ValueError(folder)
    with tarfile.open(fileobj=io.BytesIO(blob)) as tar:
        found = False
        for member in tar:
            if not member.isfile() or member.name.count('/') != 1:
                continue
            if member.name.split('/')[1].upper().startswith(('LICENSE','COPYING','NOTICE')):
                text = tar.extractfile(member).read().decode().strip()
                licenses.setdefault(text, []).append(folder)
                found = True
        if not found:
            raise ValueError(f'Missing license for {folder}')

with open('RUST-NOTICES.txt','w',encoding='utf8') as output:
    for text, packages in licenses.items():
        print('=' * 76, ', '.join(packages), '', text, '', sep='\n', file=output)
