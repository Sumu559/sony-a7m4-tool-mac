"""Locate the macOS zig compiler for cross-compiling camera payloads.

The reviewed tool shipped a Windows ``tools/zig/zig.exe``. On macOS the compiler
is installed as the ``ziglang`` wheel inside our venv; that real binary sits
next to its complete ``lib/`` tree (required by zig at runtime) and its SHA-256
is pinned in ``app/native/toolchain.json``.

Returning a real file (not a symlink) is required because the reviewed
``container.common.local_path`` explicitly rejects symbolic links.
"""
from pathlib import Path


def compiler():
    # Preferred: the pip-installed ziglang wheel inside this tool's venv.
    try:
        import importlib.util
        spec = importlib.util.find_spec('ziglang')
        if spec and spec.submodule_search_locations:
            base = Path(next(iter(spec.submodule_search_locations)))
            zig = base / 'zig'
            if zig.is_file() and not zig.is_symlink():
                return zig
    except Exception:
        pass
    # Fallback: a real binary shipped under tools/zig (if present).
    root = Path(__file__).resolve().parents[1]
    candidate = root / 'tools/zig/zig'
    if candidate.is_file() and not candidate.is_symlink():
        return candidate
    raise RuntimeError('未找到 macOS zig 编译器，请确认 .venv 已安装 ziglang==0.15.2')
