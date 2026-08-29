#!/bin/bash
# 提取一个 DNF IMG 层到项目结构：{套装}/{图层}/ 放逐帧 PNG，{套装}/{图层}_coords.json 放坐标。
# img_to_png 已修复 LINK 变体（逐帧导出）；coords 若有 link 自动解析。
# 用法: tools/dnf/extract_layer.sh <IMG路径> <套装目录(Windows)> <图层名>
IMG="$1"
SET_DIR="$2"
LAYER="$3"
TOOLS="C:/Workspace/4dev/workspace/cpp-learing/dnf-like/src/tool/tools"
PROJ_TOOLS="C:/Workspace/4dev/godot/godot-demo/tools/dnf"
TMP="$TOOLS/extract_tmp"

if [ -z "$IMG" ] || [ -z "$SET_DIR" ] || [ -z "$LAYER" ]; then
    echo "用法: extract_layer.sh <IMG> <套装目录> <图层名>"
    exit 1
fi

LAYER_DIR="$SET_DIR/$LAYER"
mkdir -p "$LAYER_DIR" "$TMP"
rm -f "$TMP"/*.png "$TMP"/coords.json "$LAYER_DIR"/*.png "$SET_DIR"/${LAYER}_coords.json

cd "$TOOLS" || exit 1
node img_to_png.js "$IMG" "$TMP" > /dev/null 2>&1
"$TOOLS/dump_img_coords.exe" --json "$IMG" > "$TMP/coords.json"

cp "$TMP"/*.png "$LAYER_DIR/"
N=$(ls "$LAYER_DIR"/*.png | wc -l)

HAS_LINK=$(python -c "
import json
d=json.load(open(r'$TMP/coords.json'))
print('1' if any(isinstance(f,dict) and 'link' in f for f in d['frames']) else '0')
")

if [ "$HAS_LINK" = "1" ]; then
    python "$PROJ_TOOLS/resolve_links.py" "$TMP/coords.json" "$SET_DIR/${LAYER}_coords.json" > /dev/null
    echo "完成: 层 $LAYER = $N PNG + coords(已解析link)"
else
    cp "$TMP/coords.json" "$SET_DIR/${LAYER}_coords.json"
    echo "完成: 层 $LAYER = $N PNG + coords"
fi
