# -*- coding: utf-8 -*-
"""NPK 完整解包流水线：npk_decoder 解包 → 全部 IMG 逐帧导出 PNG（持久归档）"""
import os
import subprocess

DECODER = r'C:/Workspace/4dev/workspace/cpp-learing/dnf-like/src/tool/tools/npk_decoder.js'
IMG2PNG = r'C:/Workspace/4dev/workspace/cpp-learing/dnf-like/src/tool/tools/img_to_png.js'
NPK_DIR = r'C:/Workspace/game/86幻境/86幻境客户端/ImagePacks2'
OUT_ROOT = r'C:/Workspace/4dev/godot/dnf-ui-frames'

NPKS = [
    'sprite_interface2_auction.NPK',
    'sprite_interface2_common.NPK',
    'sprite_interface2_ui_personalinformation.NPK',
]


def run(cmd):
    r = subprocess.run(cmd, capture_output=True, text=True, encoding='utf-8', errors='replace')
    return r.returncode, (r.stdout or '') + (r.stderr or '')


def find_imgs(out_dir):
    imgs = []
    for dp, _dn, fn in os.walk(out_dir):
        for f in fn:
            if f.lower().endswith('.img'):
                imgs.append(os.path.join(dp, f))
    return sorted(set(imgs))


def main():
    for npk in NPKS:
        name = os.path.splitext(npk)[0]
        npk_path = os.path.join(NPK_DIR, npk)
        out_dir = os.path.join(NPK_DIR, name + '_output')
        print(f'===== {npk} =====')
        if not os.path.isdir(out_dir):
            code, log = run(['node', DECODER, npk_path])
            print(f'  decode: exit={code}, output={out_dir} exists={os.path.isdir(out_dir)}')
            if code != 0:
                print('  LOG:', log[-400:])
                continue
        else:
            print('  decode: 已解包，跳过')
        imgs = find_imgs(out_dir)
        print(f'  IMG 文件 {len(imgs)} 个')
        for img in imgs:
            base = os.path.splitext(os.path.basename(img))[0]
            # 去掉 NPK 名前缀（老式平铺命名 sprite_interface2_common_xxx.img → xxx）
            short = base
            if base.lower().startswith(name.lower() + '_'):
                short = base[len(name) + 1:]
            out = os.path.join(OUT_ROOT, short)
            code, log = run(['node', IMG2PNG, img, out])
            n = len([f for f in os.listdir(out) if f.endswith('.png')]) if os.path.isdir(out) else 0
            mark = 'OK' if code == 0 and n else 'FAIL'
            print(f'    [{mark}] {short:<28} {n:>4} 帧')
            if mark == 'FAIL':
                print('        LOG:', (log or '').strip().splitlines()[-1][:160] if log.strip() else '')


if __name__ == '__main__':
    main()
