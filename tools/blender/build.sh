#!/usr/bin/env bash
# 用 Blender（后台模式，无需打开界面）重生成《早点》HD-2D 3D 资产。
#
# 用法：tools/blender/build.sh
# 产物：assets/3d/street.glb  assets/3d/chars.glb  assets/3d/tex/*.png  assets/ui/hd2d/*.png
# 环境变量：BLENDER 覆盖 Blender 可执行文件路径
set -eo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BLENDER="${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}"
HERE="$ROOT/tools/blender"

if [ ! -x "$BLENDER" ]; then
	echo "build.sh: 找不到 Blender：$BLENDER（可用 BLENDER=... 覆盖）" >&2
	exit 2
fi

echo "== street.glb"
"$BLENDER" -b --factory-startup -P "$HERE/build_street.py" 2>&1 | grep -E "^\[blender\]|^\[street\]|Error|Traceback|File \"|line [0-9]+" || true
echo "== chars.glb"
"$BLENDER" -b --factory-startup -P "$HERE/build_chars.py" 2>&1 | grep -E "^\[blender\]|Error|Traceback|File \"|line [0-9]+" || true
echo "== ui skin"
"$BLENDER" -b --factory-startup -P "$HERE/build_ui.py" 2>&1 | grep -E "^\[blender\]|Error|Traceback|File \"|line [0-9]+" || true
ls -la "$ROOT/assets/3d/"*.glb
