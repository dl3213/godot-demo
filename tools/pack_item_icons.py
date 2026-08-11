# -*- coding: utf-8 -*-
"""
装备图标打包器
==============
把三角色的装备图标（28×28 PNG）分别打包成一个角色专用图标图集，
并给 equipment.json 每个装备条目补充图标路径 + 图集内下标属性。

输入：
  dnf-asset/item_icons/icon_map.json    # 装备键 → 图标相对路径（如 GhostKnight_male/coat/sm_coat0000.png）
  dnf-asset/item_icons/                 # 图标文件根目录

输出（每角色）：
  main/player/{char}/icon_atlas.png     # 图标图集（shelf 装箱，1px padding，透明底）
  main/player/{char}/icon_atlas.json    # manifest v3: {"atlas_files": [...], "frames": [{atlas,ax,ay,w,h}]}

equipment.json 注入（每装备条目）：
  icon_atlas:  "icon_atlas.png"         # 图集文件名（相对角色目录）
  icon_frame:  17                       # 该装备图标在图集 frames 数组中的下标

用法：
  python tools/pack_item_icons.py
"""

import io
import json
import os

from PIL import Image

# ---------- 硬编码路径（本机绑定，与 tools/ 其他脚本一致） ----------
ICON_ROOT = r'C:/Workspace/4dev/godot/dnf-asset/item_icons'
ICON_MAP_JSON = os.path.join(ICON_ROOT, 'icon_map.json')
PLAYER_ROOT = r'C:/Workspace/4dev/godot/godot-demo/main/player'
CHARS = ['GhostKnight_male', 'GhostKnight_female', 'Gunner_female']

PAD = 1          # 图集内图标间距
MAX_ATLAS = 4096


def load_equipment(char):
    p = os.path.join(PLAYER_ROOT, char, 'equipment.json')
    return json.load(io.open(p, encoding='utf-8-sig'))


def save_equipment(char, data):
    p = os.path.join(PLAYER_ROOT, char, 'equipment.json')
    with io.open(p, 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False, indent=1)


def pack_char(char, icon_map):
    """打包单个角色的图标 → 图集 + manifest，返回 {装备键: 图集下标}"""
    # 1. 收集该角色所有图标（按部位/名称排序保证确定性）
    entries = []
    for key, rel in icon_map.items():
        if not key.startswith(char + '/'):
            continue
        entries.append((key, rel))
    entries.sort(key=lambda x: x[0])

    # 2. 加载图标并装箱（shelf）
    items = []  # {key, img, w, h}
    for key, rel in entries:
        p = os.path.join(ICON_ROOT, *rel.split('/'))
        if not os.path.isfile(p):
            print(f'  !! 图标缺失: {key} -> {rel}')
            continue
        img = Image.open(p).convert('RGBA')
        items.append({'key': key, 'img': img, 'w': img.width, 'h': img.height})

    # 3. shelf 装箱（单页，图标 28×28 很小，一页足够）
    cur = Image.new('RGBA', (MAX_ATLAS, MAX_ATLAS), (0, 0, 0, 0))
    x, y, row_h, max_x = 0, 0, 0, 0
    frames = []
    for it in items:
        w, h = it['w'], it['h']
        if x + w + PAD * 2 > MAX_ATLAS:
            x = 0
            y += row_h
            row_h = 0
        cur.paste(it['img'], (x + PAD, y + PAD), it['img'])
        frames.append({'atlas': 0, 'ax': x + PAD, 'ay': y + PAD, 'w': w, 'h': h})
        x += w + PAD * 2
        max_x = max(max_x, x)
        row_h = max(row_h, h + PAD * 2)
    used_h = y + row_h
    cur = cur.crop((0, 0, max(max_x, 1), max(used_h, 1)))

    # 4. 输出
    atlas_name = 'icon_atlas.png'
    manifest_name = 'icon_atlas.json'
    char_dir = os.path.join(PLAYER_ROOT, char)
    cur.save(os.path.join(char_dir, atlas_name))
    manifest = {'atlas_files': [atlas_name], 'frames': frames}
    with io.open(os.path.join(char_dir, manifest_name), 'w', encoding='utf-8') as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)

    # 5. 建立 装备键 → 图集下标 映射
    key_to_frame = {items[i]['key']: i for i in range(len(items))}
    print(f'{char}: {len(items)} 图标 → {atlas_name} ({cur.width}x{cur.height})')
    return key_to_frame


def inject_equipment(char, key_to_frame):
    """给 equipment.json 每个装备注入 icon_atlas + icon_frame"""
    data = load_equipment(char)
    injected = 0
    for slot, items in data.items():
        if not isinstance(items, dict):
            continue
        for eid, item in items.items():
            if not isinstance(item, dict):
                continue
            key = f'{char}/{slot}/{eid}'
            if key in key_to_frame:
                item['icon_atlas'] = 'icon_atlas.png'
                item['icon_frame'] = key_to_frame[key]
                injected += 1
    save_equipment(char, data)
    print(f'{char}: equipment.json 注入 {injected} 个图标属性')


def main():
    icon_map = json.load(io.open(ICON_MAP_JSON, encoding='utf-8'))
    for char in CHARS:
        key_to_frame = pack_char(char, icon_map)
        inject_equipment(char, key_to_frame)
    print('\n打包完成')


if __name__ == '__main__':
    main()
