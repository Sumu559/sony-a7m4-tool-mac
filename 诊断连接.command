#!/bin/bash
# M4 相机工具 · 只读连接诊断（不改动相机）
cd "$(dirname "$0")" || exit 1
if [ ! -x .venv/bin/python ]; then
    echo "尚未安装环境，请先双击 install.command。"
    read -r -p "按回车关闭..." _; exit 1
fi
exec .venv/bin/python -B -u -X utf8 诊断连接.py
read -r -p "按回车关闭..." _
