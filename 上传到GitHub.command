#!/bin/bash
# M4 相机工具 macOS 版 - 一键上传到 GitHub
# 只需一个 GitHub Personal Access Token（见下方说明），其余全自动。
set -e

cd "$(dirname "$0")" || exit 1
REPO="sony-a7m4-tool-mac"
OWNER="Sumu559"

echo "== M4 相机工具 · 上传到 GitHub =="
echo ""
echo "【第一步：获取令牌】（只需一次，约 30 秒）"
echo "  1. 打开: https://github.com/settings/tokens/new"
echo "  2. Note 随便填，例如: m4-mac-upload"
echo "  3. Expiration 选 90 days"
echo "  4. 勾选权限: repo （整个大类，展开后第一个）"
echo "  5. 拉到最底部点 Generate token，复制那串 ghp_ 开头的字符"
echo ""
echo "  ※ 令牌只用于本次创建仓库和推送，脚本不会保存它。"
echo ""
read -s -r -p "把令牌粘贴到这里（输入时屏幕不显示）: " TOKEN
echo ""

if [ -z "$TOKEN" ]; then
    echo "错误：令牌为空。"; read -r -p "按回车关闭..." _; exit 1
fi

# 1. Verify token and get authenticated user.
echo "验证令牌..."
USER=$(curl -s -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" https://api.github.com/user | python3 -c "import sys,json; print(json.load(sys.stdin).get('login',''))" 2>/dev/null || true)
if [ -z "$USER" ]; then
    echo "错误：令牌无效或网络异常，请检查后重试。"; read -r -p "按回车关闭..." _; exit 1
fi
echo "已验证账号: $USER"

# 2. Create the repository if it does not exist.
echo "检查/创建仓库..."
HTTP=$(curl -s -o /tmp/m4_gh_create.json -w "%{http_code}" \
    -X POST \
    -H "Authorization: Bearer $TOKEN" \
    -H "Accept: application/vnd.github+json" \
    https://api.github.com/user/repos \
    -d "{\"name\":\"$REPO\",\"description\":\"索尼 A7M4 相机工具的 Apple Silicon Mac 原生移植版（SuMu制作）\",\"private\":false,\"auto_init\":false}")
if [ "$HTTP" = "201" ]; then
    echo "仓库已创建。"
elif [ "$HTTP" = "422" ]; then
    if grep -q "already exists" /tmp/m4_gh_create.json 2>/dev/null; then
        echo "仓库已存在，将直接推送。"
    else
        echo "创建失败（422）:"; cat /tmp/m4_gh_create.json; read -r -p "按回车关闭..." _; exit 1
    fi
else
    echo "创建失败（HTTP $HTTP）:"; cat /tmp/m4_gh_create.json; read -r -p "按回车关闭..." _; exit 1
fi

# 3. Push using the token, then scrub it from git config.
echo "正在推送文件（约 500 个文件，可能需要 1-2 分钟）..."
git remote remove origin 2>/dev/null || true
git remote add origin "https://${USER}:${TOKEN}@github.com/${USER}/${REPO}.git"
if git push -u origin main; then
    echo ""
    echo "== 上传成功 =="
    echo "仓库地址: https://github.com/${USER}/${REPO}"
else
    echo "错误：推送失败，请截图反馈。"
fi

# Always remove the token from .git/config.
git remote set-url origin "https://github.com/${USER}/${REPO}.git" 2>/dev/null || true
rm -f /tmp/m4_gh_create.json
echo "（令牌痕迹已清除）"
read -r -p "按回车关闭..." _
