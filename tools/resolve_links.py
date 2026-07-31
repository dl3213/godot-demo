#!/usr/bin/env python3
"""解析 DNF IMG coords 的 LINK 结构：link 帧复用被引用帧的坐标。

img_to_png 已导出逐帧 PNG，这里只处理 coords：把 {"link":N} 的帧坐标
替换为被引用帧（N）的坐标，输出解析后的 coords JSON。

用法: python tools/resolve_links.py <coords.json> <输出.json>
"""
import json
import sys


def resolve(coords_path: str, out_path: str):
    coords = json.load(open(coords_path, encoding='utf-8'))
    frames = coords.get('frames', [])
    resolved = []
    link_count = 0
    for i, fr in enumerate(frames):
        if isinstance(fr, dict) and 'link' in fr:
            src = int(fr['link'])
            if 0 <= src < len(resolved):
                resolved.append(dict(resolved[src]))
            else:
                resolved.append({'x': 0, 'y': 0, 'w': 0, 'h': 0})
            link_count += 1
        else:
            resolved.append(dict(fr) if isinstance(fr, dict) else {'x': 0, 'y': 0, 'w': 0, 'h': 0})
    with open(out_path, 'w', encoding='utf-8') as f:
        json.dump({"count": len(resolved), "frames": resolved}, f)
    print(f"解析 {len(resolved)} 帧 coords, link {link_count} 处 -> {out_path}")
    return link_count


if __name__ == '__main__':
    if len(sys.argv) < 3:
        print("用法: resolve_links.py <coords.json> <输出.json>")
        sys.exit(1)
    resolve(sys.argv[1], sys.argv[2])
