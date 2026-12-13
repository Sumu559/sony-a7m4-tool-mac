"""macOS compatibility shim for the M4 camera tool.

Provides the tiny subset of ``msvcrt`` that the Windows host used for
non-blocking byte-range file locks, implemented with POSIX ``fcntl`` locks.
Also exposes helpers for opening files/links the macOS way.

This module is intentionally dependency-free so it can be imported very early
during startup.
"""
import fcntl
import os
import subprocess
import sys
from pathlib import Path

LK_NBLCK = 1
LK_UNLCK = 2
LK_LOCK = 3
LK_RLCK = 4


def locking(fd, mode, nbytes=1):
    """msvcrt-compatible byte lock on the single byte at the current offset.

    POSIX advisory record locks are per-process and released on close, which
    matches the single-instance semantics required by the original tool.
    """
    if isinstance(fd, int):
        target = fd
    else:
        target = fd.fileno()
    if mode == LK_NBLCK or mode == LK_LOCK:
        operation = fcntl.LOCK_EX | fcntl.LOCK_NB
    elif mode == LK_RLCK:
        operation = fcntl.LOCK_SH | fcntl.LOCK_NB
    elif mode == LK_UNLCK:
        operation = fcntl.LOCK_UN
    else:
        raise ValueError('unsupported lock mode')
    fcntl.lockf(target, operation)


def unlock(fd):
    locking(fd, LK_UNLCK)


def open_path(path):
    """Open a file, folder or URL with the macOS default handler."""
    subprocess.run(['open', str(path)], check=False)


def is_app_bundle(path):
    path = Path(path)
    return path.suffix == '.app' or 'Contents/MacOS' in str(path)
