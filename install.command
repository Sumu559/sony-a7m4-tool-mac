#!/bin/bash
# M4 Camera Tool for macOS (Apple Silicon) - one-time installer
# Double-click to create the local Python environment. Run once after cloning.
set -e

# 自动安装（由 启动.command 调用）时设置 M4_NO_PAUSE=1，避免停在等待回车。
pause() {
    if [ -z "$M4_NO_PAUSE" ]; then
        read -r -p "按回车关闭..." _
    fi
    return 0
}

cd "$(dirname "$0")" || exit 1
echo "== M4 相机工具 macOS 版 · 环境安装 =="
echo "目录: $(pwd)"

# 1. Locate a Python 3.12+ interpreter (3.13 recommended, must include tkinter/Tcl).
PY=""
for c in python3.13 python3.12 python3.11 python3; do
    if command -v "$c" >/dev/null 2>&1; then
        if "$c" -c "import sys; sys.exit(0 if sys.version_info >= (3,12) else 1)" 2>/dev/null; then
            PY="$c"; break
        fi
    fi
done
if [ -z "$PY" ]; then
    echo "错误：未找到 Python 3.12 或更高版本。"
    echo "请安装 Python 3.13（推荐）：https://www.python.org/downloads/macos/"
    echo "安装后重新双击本文件。"
    pause
    exit 1
fi
echo "使用 Python: $PY ($("$PY" --version 2>&1))"

# 2. Create venv (fresh, to avoid mixing with any stale environment).
if [ -d .venv ]; then
    echo "检测到已存在的 .venv，将删除并重建..."
    rm -rf .venv
fi
if ! "$PY" -m venv .venv; then
    echo "错误：创建虚拟环境失败。请确认 Python 安装完整（含 venv 模块）后重试。"
    pause
    exit 1
fi
VPY=".venv/bin/python"
echo "虚拟环境已创建。"

# 3. Install pinned dependencies (native macOS wheels, including zig compiler).
echo "正在安装依赖（首次约需 1-3 分钟）..."
if ! "$VPY" -m pip install --quiet --upgrade pip -r requirements.txt; then
    echo "错误：依赖安装失败。请检查网络（或代理）后重新双击本文件。"
    pause
    exit 1
fi
echo "依赖安装完成。"

# 4. Verify tkinter is usable; standalone Python builds may need Tcl/Tk paths.
if ! "$VPY" -c "import tkinter; tkinter.Tk().withdraw()" 2>/dev/null; then
    echo "警告：tkinter 图形界面未能初始化，脚本会尝试自动配置（run_mac.py 已内置 Tcl/Tk 路径修复）。"
fi

# 5. Ensure shipped native tools stay executable (some unarchivers drop mode bits).
chmod 755 tools/squashfs/sqfs2tar tools/squashfs/tar2sqfs 2>/dev/null || true

# 6. Rebuild the integrity manifest so it matches exactly the files shipped here.
"$VPY" -B resign.py

# 7. Final self-check.
echo "== 自检 =="
if ! "$VPY" -B -u run_mac.py --check; then
    echo "错误：自检未通过，请把上面的输出截图反馈。"
    pause
    exit 1
fi

echo ""
echo "== 安装完成 =="
echo "以后双击『启动.command』即可打开工具。"
echo "双击『诊断连接.command』可做只读连接诊断。"
pause
