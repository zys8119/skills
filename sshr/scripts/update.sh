#!/bin/bash
# 从 mds（mdsearch）当前资源配置拉取最新的「动态ssh映射本地端口」脚本，
# 覆盖技能内 scripts/sshr，并强制更新全局安装。

set -euo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="${SKILL_DIR}/scripts/sshr"
CONFIG="${HOME}/.mdsearch_config.json"
HEADING="动态ssh映射本地端口"

case "${1:-}" in
    -h|--help)
        echo "用法: update.sh"
        echo "  读取 mds 配置中的当前资源，提取「${HEADING}」代码块并覆盖安装 sshr"
        echo "  交互式等价操作：运行 mds，搜索「${HEADING}」，复制代码块内容粘贴到 scripts/sshr"
        exit 0
        ;;
    "") ;;
    *) echo "未知参数: $1" >&2; exit 1 ;;
esac

[ -f "$CONFIG" ] || { echo "错误：未找到 mds 配置 ${CONFIG}，请先运行 mds 配置资源" >&2; exit 1; }

url="$(awk '
    /"url"[[:space:]]*:/ {
        line = $0
        sub(/.*"url"[[:space:]]*:[[:space:]]*"/, "", line)
        sub(/".*/, "", line)
        u = line
    }
    /"current"[[:space:]]*:[[:space:]]*true/ { print u; exit }
' "$CONFIG")"

[ -n "$url" ] || { echo "错误：mds 配置中没有 current:true 的资源" >&2; exit 1; }

tmp="$(mktemp)"
trap 'rm -f "$tmp" "${DEST}.new" "${DEST}.tmp"' EXIT
curl -fsSL "$url" -o "$tmp"

awk -v h="$HEADING" '
    $0 ~ "^##[[:space:]]+" h "[[:space:]]*$" { found = 1; next }
    found && /^```/ { if (inb) exit; inb = 1; next }
    found && inb { print }
' "$tmp" > "${DEST}.new"

[ -s "${DEST}.new" ] || { echo "错误：未在 $url 中找到「${HEADING}」代码块" >&2; exit 1; }

# 去掉代码块末尾多余的空行
awk 'NF { for (i = 0; i < blank; i++) print ""; blank = 0; print; next } { blank++ }' \
    "${DEST}.new" > "${DEST}.tmp" && mv "${DEST}.tmp" "${DEST}.new"

mv "${DEST}.new" "$DEST"
chmod +x "$DEST"
echo "已更新技能脚本：$DEST"

bash "${SKILL_DIR}/scripts/install.sh" --force
