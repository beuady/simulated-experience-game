#!/usr/bin/env bash
# 文本验收：headless 跑一组状态断言，一行一个 PASS/FAIL，不渲染、不产图。
#
# 用法：
#   tools/verify.sh                 跑全部 case（退出码 0 全过 / 1 有失败 / 2 环境错误）
#   tools/verify.sh steamer-full    只跑名字匹配的 case（子串匹配；依赖会自动补跑）
#   tools/verify.sh --keep          保留 /tmp 下的 JSON 与日志便于排查
#
# 环境变量：
#   GODOT   Godot 可执行文件（默认 /Applications/Godot.app/Contents/MacOS/Godot）
#
# case 文件格式（tools/verify/cases/*.case，TSV，一行一个断言）：
#   case<TAB>启动参数<TAB>python 断言<TAB>detail 表达式<TAB>[依赖 case,逗号分隔]
#   - 断言里的 s 就是 --dump-state 产出的 JSON；
#   - @TMP@ 会替换成本次运行的临时目录（用于存档等跨 case 夹具）；
#   - 每个 case 默认带独立的 --save=@TMP@/save-<case>.json，互不污染真实存档。
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
CASES_DIR="$ROOT/tools/verify/cases"
KEEP=0
FILTERS=()

usage() {
	sed -n '2,16p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

for arg in "$@"; do
	case "$arg" in
		--keep) KEEP=1 ;;
		-h|--help) usage; exit 0 ;;
		--*) echo "verify.sh: 未知选项 $arg" >&2; exit 2 ;;
		*) FILTERS+=("$arg") ;;
	esac
done

if [ ! -x "$GODOT" ]; then
	echo "verify.sh: 找不到 Godot：$GODOT（可用 GODOT=... 覆盖）" >&2
	exit 2
fi
if ! command -v python3 >/dev/null 2>&1; then
	echo "verify.sh: 需要 python3 执行断言" >&2
	exit 2
fi
if ! ls "$CASES_DIR"/*.case >/dev/null 2>&1; then
	echo "verify.sh: $CASES_DIR 下没有 .case 文件" >&2
	exit 2
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/verify-XXXXXX")" || exit 2
cleanup() {
	if [ "$KEEP" -eq 0 ]; then rm -rf "$TMP"; fi
}
trap cleanup EXIT

C_NAME=(); C_ARGS=(); C_ASSERT=(); C_DETAIL=(); C_DEP=(); C_SEL=()

while IFS= read -r line; do
	if [[ "$line" =~ ^[[:space:]]*$ || "$line" =~ ^[[:space:]]*# ]]; then
		continue
	fi
	IFS=$'\t' read -r c_name c_args c_assert c_detail c_dep <<< "$line"
	c_name="${c_name%$'\r'}"
	if [ -z "$c_name" ]; then continue; fi
	if [ -z "${c_assert:-}" ]; then
		echo "verify.sh: case「$c_name」缺少断言列" >&2
		exit 2
	fi
	for existing in ${C_NAME[@]+"${C_NAME[@]}"}; do
		if [ "$existing" = "$c_name" ]; then
			echo "verify.sh: case 名重复：$c_name" >&2
			exit 2
		fi
	done
	C_NAME+=("$c_name")
	C_ARGS+=("${c_args:-}")
	C_ASSERT+=("$c_assert")
	C_DETAIL+=("${c_detail:-}")
	C_DEP+=("${c_dep:-}")
	C_SEL+=(0)
done < <(cat "$CASES_DIR"/*.case)

COUNT=${#C_NAME[@]}
if [ "$COUNT" -eq 0 ]; then
	echo "verify.sh: 没有可执行的 case" >&2
	exit 2
fi

index_of() {
	local target="$1" i
	for i in $(seq 0 $((COUNT - 1))); do
		if [ "${C_NAME[$i]}" = "$target" ]; then echo "$i"; return; fi
	done
	echo "-1"
}

# 选中：无过滤参数则全选；否则按子串匹配。
if [ ${#FILTERS[@]} -eq 0 ]; then
	for i in $(seq 0 $((COUNT - 1))); do C_SEL[$i]=1; done
else
	for i in $(seq 0 $((COUNT - 1))); do
		for f in "${FILTERS[@]}"; do
			case "${C_NAME[$i]}" in
				*"$f"*) C_SEL[$i]=1 ;;
			esac
		done
	done
fi
selected=0
for i in $(seq 0 $((COUNT - 1))); do
	[ "${C_SEL[$i]}" = "1" ] && selected=$((selected + 1))
done
if [ "$selected" -eq 0 ]; then
	echo "verify.sh: 没有 case 匹配：${FILTERS[*]}" >&2
	exit 2
fi

# 依赖闭包：被选中的 case 若依赖别的 case，先把它也选上（按文件顺序执行）。
changed=1
while [ "$changed" -eq 1 ]; do
	changed=0
	for i in $(seq 0 $((COUNT - 1))); do
		[ "${C_SEL[$i]}" = "1" ] || continue
		deps="${C_DEP[$i]}"
		[ -n "$deps" ] || continue
		IFS=',' read -ra DLIST <<< "$deps"
		for d in "${DLIST[@]}"; do
			j="$(index_of "$d")"
			if [ "$j" = "-1" ]; then
				echo "verify.sh: case「${C_NAME[$i]}」依赖了不存在的 case「$d」" >&2
				exit 2
			fi
			if [ "${C_SEL[$j]}" != "1" ]; then C_SEL[$j]=1; changed=1; fi
		done
	done
done

PY_SCRIPT='
import json, os, sys
path = sys.argv[1]
s = json.load(open(path, encoding="utf-8"))
expr = os.environ["VERIFY_EXPR"]
detail = os.environ.get("VERIFY_DETAIL", "")
try:
    ok = bool(eval(expr, {"s": s}))
except Exception as e:
    print("eval-error: %s: %s" % (type(e).__name__, e))
    sys.exit(3)
msg = ""
if detail:
    try:
        msg = str(eval(detail, {"s": s}))
    except Exception as e:
        msg = "detail-error: %s: %s" % (type(e).__name__, e)
if msg:
    print(msg)
sys.exit(0 if ok else 1)
'

passed=0
failed=0
errors=0
START=$(date +%s)

for i in $(seq 0 $((COUNT - 1))); do
	[ "${C_SEL[$i]}" = "1" ] || continue
	name="${C_NAME[$i]}"
	expanded="${C_ARGS[$i]//@TMP@/$TMP}"
	ARGS=()
	if [ -n "$expanded" ]; then
		read -ra ARGS <<< "$expanded"
	fi
	json="$TMP/$name.json"
	errfile="$TMP/$name.err"

	"$GODOT" --headless --path "$ROOT" -- --seed=1 "--save=$TMP/save-$name.json" \
		${ARGS[@]+"${ARGS[@]}"} "--dump-state=$json" \
		>"$TMP/$name.out" 2>"$errfile"
	rc=$?

	if [ "$rc" -ne 0 ] && [ ! -s "$json" ]; then
		first_err="$(grep -v '^WARNING:' "$errfile" | head -1)"
		printf '%-4s  %-24s  %s\n' "ERROR" "$name" "退出码 $rc · ${first_err:-无 stderr} | err=$errfile"
		errors=$((errors + 1))
		continue
	fi
	if [ ! -s "$json" ]; then
		printf '%-4s  %-24s  %s\n' "ERROR" "$name" "没有产出 JSON（退出码 $rc） | err=$errfile"
		errors=$((errors + 1))
		continue
	fi

	err_hits="$(grep -E 'SCRIPT ERROR|(^|[[:space:]])ERROR:' "$errfile" | grep -v 'ObjectDB instances were leaked' | head -3)"
	if [ -n "$err_hits" ]; then
		printf '%-4s  %-24s  %s\n' "FAIL" "$name" "stderr: $(echo "$err_hits" | tr '\n' ' ') | err=$errfile"
		failed=$((failed + 1))
		continue
	fi

	py_out="$(VERIFY_EXPR="${C_ASSERT[$i]}" VERIFY_DETAIL="${C_DETAIL[$i]}" python3 -c "$PY_SCRIPT" "$json" 2>&1)"
	py_rc=$?
	if [ "$py_rc" -eq 0 ]; then
		printf '%-4s  %-24s  %s\n' "PASS" "$name" "${py_out:-ok}"
		passed=$((passed + 1))
	elif [ "$py_rc" -eq 1 ]; then
		printf '%-4s  %-24s  %s\n' "FAIL" "$name" "${py_out:-断言为假} | json=$json"
		failed=$((failed + 1))
	else
		printf '%-4s  %-24s  %s\n' "FAIL" "$name" "${py_out:-断言执行失败} | json=$json"
		failed=$((failed + 1))
	fi
done

END=$(date +%s)
ELAPSED=$((END - START))
echo "$passed passed, $failed failed, $errors errors  (${ELAPSED}s)"
if [ "$KEEP" -eq 1 ]; then
	echo "产物保留在 $TMP"
fi

if [ "$errors" -gt 0 ]; then exit 2; fi
if [ "$failed" -gt 0 ]; then exit 1; fi
exit 0
