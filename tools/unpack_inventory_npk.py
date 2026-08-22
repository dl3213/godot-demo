# -*- coding: utf-8 -*-
"""两个 inventory NPK 全量解包：所有 IMG 的全部帧 → PNG（持久归档）"""
import os
import subprocess

TOOL = r'C:/Workspace/4dev/workspace/cpp-learing/dnf-like/src/tool/tools/img_to_png.js'
NPK_DIR = r'C:/Workspace/game/86幻境/86幻境客户端/ImagePacks2'
OUT_ROOT = r'C:/Workspace/4dev/godot/dnf-ui-frames'

JOBS = [
    # (IMG 所在解包目录, IMG 文件名, 输出子目录)
    ('sprite_interface_newstyle_windows_inventory_output',
     'sprite_interface_newstyle_windows_inventory_inventory.img', 'inventory'),
    ('sprite_interface_newstyle_windows_inventory_output',
     'sprite_interface_newstyle_windows_inventory_inventory_cn.img', 'inventory_cn'),
    ('sprite_interface_newstyle_windows_inventory_output',
     'sprite_interface_newstyle_windows_inventory_inventory_tw.img', 'inventory_tw'),
    ('sprite_interface_newstyle_windows_inventory_output',
     'sprite_interface_newstyle_windows_inventory_epiceffect.img', 'epiceffect'),
    ('sprite_interface_newstyle_windows_inventory_output',
     'sprite_interface_newstyle_windows_inventory_slot_add_effect.img', 'slot_add_effect'),
    ('sprite_interface_newstyle_windows_inventory(ex)_output',
     'sprite_interface_newstyle_windows_inventory_inventory.img', 'ex_inventory'),
    ('sprite_interface_newstyle_windows_inventory(ex)_output',
     'sprite_interface_newstyle_windows_inventory_inventory_tw.img', 'ex_inventory_tw'),
    ('sprite_interface_newstyle_windows_inventory(ex)_output',
     'sprite_interface_newstyle_windows_inventory_slot_add_effect.img', 'ex_slot_add_effect'),
]


def main():
    total = 0
    for subdir, img_name, out_name in JOBS:
        img = os.path.join(NPK_DIR, subdir, img_name)
        out = os.path.join(OUT_ROOT, out_name)
        if not os.path.exists(img):
            print(f'!! IMG 缺失: {img}')
            continue
        r = subprocess.run(['node', TOOL, img, out],
                           capture_output=True, text=True, encoding='utf-8', errors='replace')
        last = (r.stdout or '').strip().splitlines()[-1] if (r.stdout or '').strip() else 'ERR'
        n = len([f for f in os.listdir(out) if f.endswith('.png')]) if os.path.isdir(out) else 0
        total += n
        print(f'{out_name:<20} {n:>4} 帧   [{last[-40:]}]')
    print(f'\n合计 {total} 帧 → {OUT_ROOT}')


if __name__ == '__main__':
    main()
