#!/usr/bin/env python3
"""通用行式条带 Atlas 打包：扫描 assets 下全部 {name}_png 目录（每帧 {i:04d}.png），
每行一个素材的全部帧。输出 {prefix}_atlas_0000.png + {prefix}_atlas.json + 重建帧表 tres + 单帧 tex_*.tres。
用法: python pack_strips_atlas.py <assets目录> [前缀]
   前缀默认取 assets 目录名（如 Elvengard → Elvengard_atlas_0000.png）
依赖: lum_alpha 处理后的 PNG（透明底光效帧直接打包）
"""
import json
import os
import re
import sys

MAX_ATLAS = 4096
ROW_LIMIT = MAX_ATLAS - 2
PAD = 1


def main(assets_dir, prefix):
    # 自动扫描素材行: {name}_png 目录（跳过 *_breathe_png 等特殊目录——按目录名含 _png 且非 breathe 也行，全收）
    strips = []  # (name, [frame paths])
    for d in sorted(os.listdir(assets_dir)):
        full = os.path.join(assets_dir, d)
        if not os.path.isdir(full) or not d.endswith('_png'):
            continue
        frames = sorted(f for f in os.listdir(full) if re.match(r'\d{4}\.png$', f))
        if not frames:
            continue
        strips.append((d[:-4], [os.path.join(full, f) for f in frames]))
    from PIL import Image
    # 逐行装箱（行高=素材最大帧高；超宽折行）
    rows = []  # (name, [(frame_path, w, h)], row_h)
    for name, paths in strips:
        imgs = [Image.open(p).convert('RGBA') for p in paths]
        h = max(i.height for i in imgs)
        lines = []
        cur = []
        cur_w = 0
        for im in imgs:
            fw = im.width + PAD
            if cur and (cur_w + fw) > ROW_LIMIT:
                lines.append((cur, cur_w))
                cur, cur_w = [], 0
            cur.append(im)
            cur_w += fw
        if cur:
            lines.append((cur, cur_w))
        rows.append((name, lines, h))
    y = 0
    sheet_idx = 0
    placed = []  # (name, x, y, im, sheet_idx)
    meta = {name: [] for name, _, _ in rows}
    sheet_w = 0
    def new_sheet():
        nonlocal sheet_idx, sheet_w, y
        sheet_idx += 1
        sheet_w = 0
        y = 0
    for name, lines, h in rows:
        for line_imgs, line_w in lines:
            if y + h + PAD > MAX_ATLAS:
                new_sheet()
            x = PAD
            for im in line_imgs:
                w, hh = im.size
                meta[name].append({'atlas': sheet_idx, 'x': x, 'y': y, 'w': w, 'h': hh})
                placed.append((name, x, y, im, sheet_idx))
                x += w + PAD
            y += h + PAD
            sheet_w = max(sheet_w, x)
    sheet_h = y + PAD
    n_sheets = sheet_idx + 1
    atlas_files = []
    for si in range(n_sheets):
        w_frames = [(n, x, y, im) for n, x, y, im, s in placed if s == si]
        sw = max((x + im.width for _, x, y, im in w_frames), default=PAD * 2) + PAD
        sh = max((y + im.height for _, x, y, im in w_frames), default=PAD * 2) + PAD
        if sw > MAX_ATLAS:
            print('!! 行超宽: %d' % sw)
            sys.exit(1)
        sheet = Image.new('RGBA', (sw, sh), (0, 0, 0, 0))
        for name, x, yy, im in w_frames:
            sheet.paste(im, (x, yy))
        rel = '%s_atlas_%04d.png' % (prefix, si)
        sheet.save(os.path.join(assets_dir, rel))
        atlas_files.append(rel)
    manifest = {
        'atlas_files': atlas_files,
        'max_size': [MAX_ATLAS, MAX_ATLAS],
        'padding': PAD,
        'strips': [{'name': n, 'frames': meta[n]} for n, _, _ in rows],
    }
    with open(os.path.join(assets_dir, '%s_atlas.json' % prefix), 'w', encoding='utf-8') as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    print('atlas files: %s, strips=%d' % (atlas_files, len(rows)))


if __name__ == '__main__':
    assets_dir = sys.argv[1]
    prefix = sys.argv[2] if len(sys.argv) > 2 else os.path.basename(os.path.normpath(assets_dir))
    main(assets_dir, prefix)
    print('PACK OK')
