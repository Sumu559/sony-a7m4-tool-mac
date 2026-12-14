#!/bin/bash
# M4 相机工具 macOS 启动器 (Apple Silicon)
# 自动定位工具本体，脚本放在任意位置（如桌面）均可双击运行。

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"

# 候选工具目录：脚本同目录 → 常见位置
CANDIDATES=(
  "$SELF_DIR"
  "$HOME/Desktop/M4相机工具_Mac_1.03"
  "$HOME/M4相机工具_Mac_1.03"
  "$HOME/WorkBuddy/2026-12-13-21-12-57/M4相机工具_Mac_1.03"
)

TOOL_DIR=""
for d in "${CANDIDATES[@]}"; do
  if [ -x "$d/.venv/bin/python" ] && [ -f "$d/run_mac.py" ]; then
    TOOL_DIR="$d"
    break
  fi
done

if [ -z "$TOOL_DIR" ]; then
  echo "未找到 M4 工具本体。请保留整个 M4相机工具_Mac_1.03 目录（含 .venv 与 run_mac.py）。" >&2
  echo "已查找: ${CANDIDATES[*]}" >&2
  read -r -p "按回车键关闭..." _
  exit 1
fi

cd "$TOOL_DIR" || exit 1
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
