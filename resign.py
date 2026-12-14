#!/usr/bin/env python3
"""Rebuild app/release.json integrity manifest for the macOS package.

The reviewed tool locks every shipped file by SHA-256. The macOS port removes
the Windows Python runtime and WinUSB driver bundle, keeps the reviewed protocol
sources, and adds macOS compatibility modules plus a macOS zig compiler. This
script recomputes the manifest so the built-in verify_release() stays effective
over exactly the files that ship.

Usage: python3 resign.py
"""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent
MANIFEST = ROOT / 'app/release.json'
ORIGINAL = json.loads(MANIFEST.read_text(encoding='utf-8'))


def sha256(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def _is_cache(path):
    """Runtime caches are regenerated locally and never shipped."""
    parts = set(path.parts)
    return '__pycache__' in parts or path.suffix.lower() == '.pyc'


def build():
    files = {}

    # 1. All files under app/ that exist in this macOS package.
    for path in sorted((ROOT / 'app').rglob('*')):
        if not path.is_file() or _is_cache(path):
            continue
        rel = path.relative_to(ROOT).as_posix()
        if rel == 'app/release.json':
            continue  # manifest cannot hash itself
        files[rel] = sha256(path)

    # 2. Pure-Python vendor modules that exist here (skip Windows binaries).
    for top in ('vendor/python', 'vendor/usb'):
        base = ROOT / top
        if not base.exists():
            continue
        for path in sorted(base.rglob('*')):
            if not path.is_file() or _is_cache(path):
                continue
            if path.suffix.lower() in ('.pyd', '.dll', '.so'):
                continue
            rel = path.relative_to(ROOT).as_posix()
            files[rel] = sha256(path)

    # 3. Native tools shipped with the macOS package.
    for rel in ('tools/zig/zig', 'tools/squashfs/sqfs2tar', 'tools/squashfs/tar2sqfs'):
        path = ROOT / rel
        if path.exists():
            files[rel] = sha256(path)

    # 4. Documentation and licenses that actually exist.
    for name in ('README.md', 'THIRD_PARTY.md', '使用说明.md', 'Mac使用说明.md', '诊断连接.py'):
        path = ROOT / name
        if path.exists():
            files[name] = sha256(path)

    manifest = dict(ORIGINAL)
    manifest['files'] = files
    # Platform-neutral / updated metadata.
    manifest['startup_trust'] = 'macos_libusb_direct_inventory'
    manifest['integrity_cache'] = 'macos_state_dir_read'
    manifest.pop('python_sha256', None)
    manifest.pop('gui_runtime_sha256', None)
    manifest['platform'] = 'macos'
    manifest['architecture'] = 'arm64'
    MANIFEST.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print('manifest rebuilt:', len(files), 'files')


if __name__ == '__main__':
    build()
