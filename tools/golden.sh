#!/usr/bin/env bash
# golden 基线：冻结当前默认玩法的输出，供后续改动逐字节对比。
#
# 用法：
#   tools/golden.sh freeze   用当前代码生成基线（覆盖 production/qa/golden/）
#   tools/golden.sh check    重新生成并比较；有差异时退出码 1
#
# 基线内容：
#   production/qa/golden/econ-golden.tsv       200 个种子 × 13 组结果 + 按天明细
#   production/qa/golden/shots/<6 状态>.png     1280x720 界面图
#   production/qa/golden/meta.txt              commit / Godot 版本 / 生成时间
set -eo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
GOLDEN="$ROOT/production/qa/golden"
MODE="${1:-check}"

gen() {
	local dir="$1"
	mkdir -p "$dir"
	# 经济模拟：默认 200 个种子；结果只取 --out 文件，stdout 丢弃。
	"$GODOT" --headless --path "$ROOT" -s res://tools/econ_sim.gd -- 200 --out="$dir/econ-golden.tsv" > /dev/null
	OUT_DIR="$dir/shots" "$ROOT/tools/shots.sh" > /dev/null
}

case "$MODE" in
	freeze)
		gen "$GOLDEN"
		{
			echo "commit: $(git -C "$ROOT" rev-parse HEAD)"
			echo "dirty:  $(git -C "$ROOT" status --porcelain | wc -l | tr -d ' ') 个未提交文件"
			echo "godot:  $("$GODOT" --version)"
			echo "frozen: $(date '+%Y-%m-%d %H:%M:%S %z')"
			echo "cmd:    tools/golden.sh freeze"
		} > "$GOLDEN/meta.txt"
		echo "golden 已冻结到 production/qa/golden/"
		;;
	check)
		if [ ! -f "$GOLDEN/econ-golden.tsv" ]; then
			echo "没有 golden，先运行 tools/golden.sh freeze" >&2
			exit 2
		fi
		TMP="$(mktemp -d)"
		gen "$TMP"
		STATUS=0
		if diff -u "$GOLDEN/econ-golden.tsv" "$TMP/econ-golden.tsv"; then
			echo "econ-golden.tsv 一致"
		else
			echo "econ-golden.tsv 有差异（上面是 diff）" >&2
			STATUS=1
		fi
		for f in prep service settle choice zhou ending; do
			if cmp -s "$GOLDEN/shots/$f.png" "$TMP/shots/$f.png"; then
				echo "shots/$f.png 一致"
			else
				echo "shots/$f.png 有差异（新图：$TMP/shots/$f.png）" >&2
				STATUS=1
			fi
		done
		if [ "$STATUS" -eq 0 ]; then
			echo "golden 校验通过"
			rm -f "$TMP"/shots/*.png "$TMP"/*.tsv 2>/dev/null || true
			rmdir "$TMP"/shots "$TMP" 2>/dev/null || true
		else
			echo "本次输出与 golden 不同：确认是有意改动后，再运行 tools/golden.sh freeze" >&2
		fi
		exit "$STATUS"
		;;
	*)
		echo "用法：tools/golden.sh freeze|check" >&2
		exit 2
		;;
esac
