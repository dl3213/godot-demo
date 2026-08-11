# -*- coding: utf-8 -*-
"""
装备图标提取工具
================
从 DNF 客户端 NPK 中提取装备图标（道具栏小图标），按装备 ID 输出 PNG。

流程：
  1. 读 _icon_map.txt（装备 eid → IMG 路径 + 帧索引 的映射，由 dnf_icon_mapper 生成）
  2. 汇总所需 NPK 清单，缺失的解包（npk_decoder.js）
  3. 对每个 IMG 导出 PNG 帧（img_to_png.js），帧存 _frames/ 缓存
  4. 按帧索引复制图标 → dnf-asset/item_icons/{角色}/{部位}/{eid}.png
  5. 生成 icon_map.json（eid → 图标文件相对路径）

依赖（Node 工具，来自 cpp-learing 项目）：
  npk_decoder.js / img_to_png.js  —— DNF NPK/IMG 解析器（MIT, ExtractorSharp）

用法：
  python tools/extract_item_icons.py [icon_map.txt 路径]
"""

import io
import json
import os
import re
import shutil
import subprocess
import sys

# ---------- 硬编码路径（本机绑定，与 tools/ 其他脚本一致） ----------
NPK_DIR = r'C:/Workspace/game/86幻境/86幻境客户端/ImagePacks2'
TOOL_DIR = r'C:/Workspace/4dev/workspace/cpp-learing/dnf-like/src/tool/tools'
OUT_ROOT = r'C:/Workspace/4dev/godot/dnf-asset/item_icons'
FRAMES_DIR = os.path.join(OUT_ROOT, '_frames')   # IMG 帧缓存
ICON_MAP_JSON = os.path.join(OUT_ROOT, 'icon_map.json')

DEFAULT_MAP = r'C:/Workspace/4dev/godot/godot-demo/_icon_map.txt'

# IMG 路径前缀 → NPK 名（不含 .NPK）
NPK_PREFIX = [
    ('item/avatar/swordman/',     'sprite_item_avatar_swordman'),
    ('item/avatar/atswordman/',   'sprite_item_avatar_atswordman'),
    ('item/avatar/atgunner/',     'sprite_item_avatar_atgunner'),
    ('item/weapon/swordman/',     'sprite_item_weapon_swordman'),
    ('item/weapon/gunner/',       'sprite_item_weapon_gunner'),
    ('item/new_equipment/01_weapon/swordman/beamswd/', 'sprite_item_new_equipment_01_weapon_swordman_beamswd'),
    ('item/new_equipment/01_weapon/swordman/club/',    'sprite_item_new_equipment_01_weapon_swordman_club'),
    ('item/new_equipment/01_weapon/swordman/katana/',  'sprite_item_new_equipment_01_weapon_swordman_katana'),
    ('item/new_equipment/01_weapon/swordman/lswd/',    'sprite_item_new_equipment_01_weapon_swordman_lswd'),
    ('item/new_equipment/01_weapon/swordman/sswd/',    'sprite_item_new_equipment_01_weapon_swordman_sswd'),
    ('item/new_equipment/01_weapon/gunner/revolver/',  'sprite_item_new_equipment_01_weapon_gunner_revolver'),
    # 以下 NPK 客户端缺失（私服特有皮肤），映射存在但会跳过
    ('character/atswordman/atequipment/avatar/icon/', None),
    ('character/shizuku/skin/',    None),
    ('character/shizuku/skin2/',   None),
]


def parse_icon_map(path):
    """解析 _icon_map.txt → [ {char, slot, eid, img, frame} ]"""
    entries = []
    cur_char = None
    for line in io.open(path, encoding='utf-8'):
        line = line.strip()
        if not line:
            continue
        m = re.match(r'^=== (\S+) \((\d+) 件成功\) ===$', line)
        if m:
            cur_char = m.group(1)
            continue
        if line.startswith('===') or '→' not in line:
            continue
        left, right = line.split('→', 1)
        slot, eid = left.strip().split('.', 1)
        m2 = re.match(r'^(.+\.img) #(\d+)$', right.strip())
        if not m2:
            continue
        entries.append({
            'char': cur_char, 'slot': slot, 'eid': eid,
            'img': m2.group(1), 'frame': int(m2.group(2)),
        })
    return entries


def npk_for(img_path):
    """IMG 路径 → (NPK 名 or None, 是否跳过)"""
    lower = img_path.lower()
    for prefix, npk in NPK_PREFIX:
        if lower.startswith(prefix):
            return npk
    return None


def ensure_npk_unpacked(npk):
    """解包 NPK → 返回 _output 目录；已解包则直接返回"""
    out_dir = os.path.join(NPK_DIR, npk + '_output')
    if os.path.isdir(out_dir):
        return out_dir
    print(f'[解包] {npk}.NPK')
    r = subprocess.run(
        ['node', os.path.join(TOOL_DIR, 'npk_decoder.js'),
         os.path.join(NPK_DIR, npk + '.NPK')],
        capture_output=True, text=True, encoding='utf-8', errors='replace')
    if r.returncode != 0:
        print('  ERR:', (r.stderr or r.stdout)[-500:])
        return None
    return out_dir if os.path.isdir(out_dir) else None


def find_img_file(out_dir, img_basename, npk):
    """在 _output 目录里定位 IMG 文件。

    新 NPK 保留路径:  sprite/{原路径}/{basename}.img
    老 NPK 平铺命名:  {npk}_{basename}.img
    """
    target = img_basename.lower()
    flat = npk.lower() + '_' + target
    for root, _dirs, files in os.walk(out_dir):
        for f in files:
            if f.lower() == target or f.lower() == flat:
                return os.path.join(root, f)
    return None


def export_frames(img_file, npk):
    """IMG → PNG 帧，缓存到 _frames/{npk}/{img名}_png/；返回帧目录"""
    base = os.path.splitext(os.path.basename(img_file))[0]
    frame_dir = os.path.join(FRAMES_DIR, npk, base + '_png')
    if os.path.isdir(frame_dir) and os.listdir(frame_dir):
        return frame_dir
    os.makedirs(frame_dir, exist_ok=True)
    print(f'[导出帧] {os.path.basename(img_file)}')
    r = subprocess.run(
        ['node', os.path.join(TOOL_DIR, 'img_to_png.js'), img_file, frame_dir],
        capture_output=True, text=True, encoding='utf-8', errors='replace')
    if r.returncode != 0:
        print('  ERR:', (r.stderr or r.stdout)[-500:])
    return frame_dir


def main():
    map_path = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_MAP
    entries = parse_icon_map(map_path)
    print(f'映射总数: {len(entries)}')

    # 1. 按 NPK 分组
    by_npk = {}
    skipped = []
    for e in entries:
        npk = npk_for(e['img'])
        if npk is None:
            skipped.append(e)
            continue
        by_npk.setdefault(npk, []).append(e)
    print(f'涉及 NPK: {len(by_npk)} 个，跳过(无NPK): {len(skipped)} 条')
    for k in sorted(by_npk):
        print(f'  {k}: {len(by_npk[k])} 条')

    # 2. 解包 + 导出帧 + 复制图标
    icon_map = {}
    ok = fail = 0
    for npk in sorted(by_npk):
        out_dir = ensure_npk_unpacked(npk)
        if not out_dir:
            print(f'  !! {npk} 解包失败，跳过')
            continue
        # 每 NPK 内按 img 去重
        for e in by_npk[npk]:
            img_basename = os.path.basename(e['img'])
            img_file = find_img_file(out_dir, img_basename, npk)
            if not img_file:
                print(f'  !! 未找到 {e["img"]} → 实际文件 {img_basename}（{npk}）')
                fail += 1
                continue
            frame_dir = export_frames(img_file, npk)
            src = os.path.join(frame_dir, f'{e["frame"]:04d}.png')
            if not os.path.isfile(src):
                print(f'  !! 帧缺失 {e["eid"]} ({img_basename} #{e["frame"]})')
                fail += 1
                continue
            dst_dir = os.path.join(OUT_ROOT, e['char'], e['slot'])
            os.makedirs(dst_dir, exist_ok=True)
            dst = os.path.join(dst_dir, e['eid'] + '.png')
            if not os.path.isfile(dst):
                shutil.copy2(src, dst)
            rel = os.path.relpath(dst, OUT_ROOT).replace('\\', '/')
            icon_map[f"{e['char']}/{e['slot']}/{e['eid']}"] = rel
            ok += 1

    # 3. 写 icon_map.json
    with io.open(ICON_MAP_JSON, 'w', encoding='utf-8') as f:
        json.dump(icon_map, f, ensure_ascii=False, indent=1)
    print(f'\n成功 {ok} / 失败 {fail} / 跳过 {len(skipped)}')
    print(f'图标目录: {OUT_ROOT}')
    print(f'映射文件: {ICON_MAP_JSON}')


if __name__ == '__main__':
    main()
