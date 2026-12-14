#!/bin/bash
# M4 相机工具 macOS 启动器 (Apple Silicon)
# 自动定位工具本体，脚本放在任意位置（如桌面）均可双击运行。

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"

# 候选工具目录：脚本同目录 → 常见位置
CANDIDATES=(
  "$SELF_DIR"
  "$HOME/Desktop/M4相机工具_Mac_1.03"
  "$HOME/Downloads/M4相机工具_Mac_1.03"
  "$HOME/M4相机工具_Mac_1.03"
)

TOOL_DIR=""
for d in "${CANDIDATES[@]}"; do
  if [ -f "$d/run_mac.py" ] && [ -f "$d/app/entry.py" ]; then
    TOOL_DIR="$d"
    break
  fi
done

if [ -z "$TOOL_DIR" ]; then
  echo "未找到工具程序文件。" >&2
  echo "请确认已把压缩包完整解压，并让『启动.command』与 app/、run_mac.py 待在同一个文件夹里。" >&2
  echo "已查找：${CANDIDATES[*]}" >&2
  read -r -p "按回车键关闭..." _
  exit 1
fi

cd "$TOOL_DIR" || exit 1

# 首次使用：运行环境还没装（.venv 不存在）时自动补装，
# 避免用户跳过 install.command 直接启动而误以为压缩包损坏。
if [ ! -x .venv/bin/python ]; then
  echo "== 首次使用：正在安装运行环境 =="
  echo "这一步只需一次，约 1-3 分钟，需要联网。"
  echo ""
  if ! M4_NO_PAUSE=1 bash "$TOOL_DIR/install.command"; then
    echo ""
    echo "环境安装失败。请手动双击同目录的 install.command，按提示解决后再次启动。" >&2
    read -r -p "按回车键关闭..." _
    exit 1
  fi
  echo ""
fi

PY="$TOOL_DIR/.venv/bin/python"

# macOS: libusb can only seize a USB interface held by the kernel mass-storage
# driver when running as root. Elevate with sudo *inside this terminal session*.
# On macOS 15.3+, processes spawned by "do shell script ... with administrator
# privileges" fail IOCreatePlugInInterfaceForService (kIOReturnNoResources),
# while a sudo child of Terminal.app can capture the interface normally.
# Set M4_NO_ELEVATE=1 to stay unprivileged (read-only diagnostics will still work,
# but any camera USB operation will report "Access denied").
if [ "$(id -u)" -ne 0 ] && [ -z "$M4_NO_ELEVATE" ]; then
  echo "== M4 相机工具 · 需要管理员权限 =="
  echo "macOS 要求管理员权限才能接管相机的 USB 接口。"
  echo "请在下方终端里输入开机密码（输入时屏幕不显示字符是正常的）。"
  exec sudo "$PY" -B -u -X utf8 "$TOOL_DIR/run_mac.py" "$@"
fi

exec "$PY" -B -u -X utf8 "$TOOL_DIR/run_mac.py" "$@"
