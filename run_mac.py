#!/usr/bin/env python3
"""macOS launcher for the M4 camera tool.

Sets up sys.path so that the venv's native packages (pyusb, libusb_package with
a macOS dylib, pyelftools, dissect, cryptography) take precedence over the
bundled pure-Python vendor copies. The reviewed app/ sources are unchanged by
this; only import ordering is controlled here.
"""
import os
import sys
from pathlib import Path

# tkinter needs explicit Tcl/Tk library paths with some standalone Python builds.
_BASE = Path(sys.base_prefix)
for _sub in ('lib/tcl9.0', 'lib/tcl8.6'):
    if (_BASE / _sub / 'init.tcl').exists():
        os.environ.setdefault('TCL_LIBRARY', str(_BASE / _sub))
        break
for _sub in ('lib/tk9.0', 'lib/tk8.6'):
    if (_BASE / _sub / 'tk.tcl').exists():
        os.environ.setdefault('TK_LIBRARY', str(_BASE / _sub))
        break

ROOT = Path(__file__).resolve().parent
APP = ROOT / 'app'

# Only the reviewed app sources are added. Third-party packages resolve from the
# venv's native macOS wheels; the bundled vendor/ tree holds Windows binaries.
for rel in ('app', 'app/container', 'app/provider', 'app/reader', 'app/workflow',
            'app/ui', 'app/receiver_stock', 'app/receiver_custom',
            'app/receiver_shared', 'app/menu_stock', 'app/menu_custom',
            'app/protocol', 'app/usb', 'app/writer', 'app/native', 'app/reader_verify'):
    p = str(ROOT / rel)
    if p not in sys.path:
        sys.path.insert(0, p)

from data_paths import data_root
os.environ['ZIG_GLOBAL_CACHE_DIR'] = str(data_root(ROOT) / 'cache/zig-global')
os.environ['ZIG_LOCAL_CACHE_DIR'] = str(data_root(ROOT) / 'cache/zig-local')
os.environ.setdefault('PYTHONUTF8', '1')


def main():
    # On macOS all third-party dependencies come from the venv (native wheels).
    # The bundled vendor/ tree contains Windows binaries and must not shadow them.
    import sys as _sys
    _sys.path[:] = [p for p in _sys.path
                    if 'vendor/python' not in p and 'vendor/usb' not in p]

    # Several job modules call common.dependencies(), which re-inserts the
    # bundled vendor/python tree (Windows wheels) at sys.path[0] at runtime.
    # Preload the venv's native macOS cryptography first: sys.modules keeps the
    # package pinned to the arm64 build with _rust.abi3.so, so the Windows
    # _rust.pyd / .pyi stub cannot shadow it (otherwise "Encoding" is missing).
    try:
        import cryptography  # noqa: F401
        import cryptography.hazmat.primitives.serialization  # noqa: F401
    except ImportError as exc:
        print('警告：无法加载 cryptography（%s），生成补丁可能不可用；'
              '请重新运行 install.command。' % exc, file=sys.stderr)

    from product_version import VERSION
    from product_integrity import verify_release
    verify_release()
    from operation_session import new_session, ensure_session

    args = sys.argv[1:]
    if args:
        action, *rest = args
        if action == 'agent':
            import agent_api
            raise SystemExit(agent_api.main(rest))
        elif action.startswith('simple-') or action in ('flow-setup', 'flow-rebind'):
            ensure_session()
            import runpy
            if action in ('flow-setup', 'flow-rebind'):
                import wizard
                import json
                name = 'setup' if action == 'flow-setup' else 'rebind'
                print(json.dumps(wizard.act(name), ensure_ascii=False))
            else:
                target = APP / 'workflow/simple_workflow.py'
                sys.argv = [str(target), action[7:], *rest]
                runpy.run_path(str(target), run_name='__main__')
        elif action == '--check':
            import json
            print(json.dumps(dict(version=VERSION, integrity=True,
                                  platform='macos', device_operations=0)))
        else:
            raise SystemExit('不支持的操作: ' + action)
    else:
        new_session()
        import simple_app
        simple_app.main()


if __name__ == '__main__':
    main()
