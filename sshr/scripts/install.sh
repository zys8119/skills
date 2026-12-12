#!/bin/bash
# 幂等确保全局可用 sshr 命令：已安装则跳过，--force 时用技能内脚本覆盖

set -euo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${SKILL_DIR}/scripts/sshr"
FORCE=false

case "${1:-}" in
    -f|--force) FORCE=true ;;
    -h|--help)
        echo "用法: install.sh [--force]"
        echo "  确保全局可用 sshr；已安装则跳过，--force 时覆盖安装"
        exit 0
        ;;
    "") ;;
    *) echo "未知参数: $1" >&2; exit 1 ;;
esac

[ -f "$SRC" ] || { echo "错误：技能内脚本不存在：$SRC" >&2; exit 1; }

if command -v sshr >/dev/null 2>&1; then
    existing="$(command -v sshr)"
    if ! $FORCE; then
        echo "sshr 已安装：${existing}，跳过"
        exit 0
    fi
    if [ -w "$existing" ]; then
        cp "$SRC" "$existing"
        chmod +x "$existing"
        echo "已更新：$existing"
        exit 0
    fi
    echo "sshr 已安装但当前用户不可写：$existing" >&2
    echo "请手动执行：sudo cp '$SRC' '$existing' && sudo chmod +x '$existing'" >&2
    exit 1
fi

target="${HOME}/.local/bin/sshr"
mkdir -p "$(dirname "$target")"
cp "$SRC" "$target"
chmod +x "$target"
echo "已安装：$target"

case ":${PATH}:" in
    *":$(dirname "$target"):"*) ;;
    *) echo "提示：$(dirname "$target") 不在 PATH 中，请加入 PATH 后重新打开终端" >&2 ;;
esac
