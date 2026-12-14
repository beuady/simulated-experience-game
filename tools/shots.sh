#!/usr/bin/env bash
# 一键截图：把六个界面状态各存一张 PNG。
#
# 用法：
#   tools/shots.sh [标签] [游戏启动参数...]
#
#   标签默认 shots，输出到 production/qa/evidence/godot-slice/<标签>/。
#   其余参数原样转给游戏，例如：
#     tools/shots.sh variant-a --balance=data/variants/a.json
#     tools/shots.sh baseline --seed=7 --speed=2
#
# 环境变量：
#   GODOT      Godot 可执行文件（默认 /Applications/Godot.app/Contents/MacOS/Godot）
#   OUT_DIR    直接指定输出目录（优先于标签）
#
# 每个状态一张图：prep service settle choice zhou ending。
set -eo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"

TAG="shots"
EXTRA=()
for arg in "$@"; do
	case "$arg" in
		--*) EXTRA+=("$arg") ;;
		*) TAG="$arg" ;;
	esac
done

OUT_DIR="${OUT_DIR:-$ROOT/production/qa/evidence/godot-slice/$TAG}"
mkdir -p "$OUT_DIR"

STATES=(prep service settle choice zhou ending)
TMP_LOG="${TMPDIR:-/tmp}/zaodian-shots-$$"
START=$(date +%s)

SEEN=" "
for state in "${STATES[@]}"; do
	# 同一状态只截一次：脚本内重复的状态直接跳过（--shot 自身还会按状态哈希缓存）。
	case "$SEEN" in
		*" $state "*) continue ;;
	esac
	SEEN="$SEEN$state "
	if ! "$GODOT" --path "$ROOT" --windowed --resolution 1280x720 \
		-- --state="$state" --shot="$OUT_DIR/$state.png" "${EXTRA[@]}" \
		> "$TMP_LOG.log" 2>&1; then
		echo "截图失败：$state" >&2
		tail -20 "$TMP_LOG.log" >&2
		exit 1
	fi
	if [ ! -s "$OUT_DIR/$state.png" ]; then
		echo "截图缺失：$OUT_DIR/$state.png" >&2
		tail -20 "$TMP_LOG.log" >&2
		exit 1
	fi
	echo "  $state.png"
done

END=$(date +%s)
ELAPSED=$((END - START))
echo "6 张已写入 ${OUT_DIR}（${ELAPSED}s）"
