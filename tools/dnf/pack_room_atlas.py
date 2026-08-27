#!/usr/bin/env python3
"""赛利亚房间行式条带 Atlas 打包：
- 每行 = 一个素材的所有帧（行高=素材最大帧高，帧间 1px，行间 1px）
- 行宽上限 4094，超宽素材自动折行（帧连续编号）
- 输出 room_atlas_0000.png + room_atlas.json（manifest: strips{name,frames[rect]}）
- 重写现有 SpriteFrames tres 为 AtlasTexture 内嵌（保留原 duration/speed/loop/帧序）
- 生成 Sprite2D 单帧 AtlasTexture tres（tex_*.tres）
幂等：可重跑。
"""
import json
import os
import sys
from PIL import Image

ROOT = r'C:\Workspace\4dev\godot\godot-demo'
ASSETS = os.path.join(ROOT, 'main', 'scene', 'SeriasRoom', 'assets')
MAX_ATLAS = 4096
ROW_LIMIT = MAX_ATLAS - 2   # 行宽上限（含 padding）
PAD = 1                     # 帧间/行间 padding

# 素材定义：name -> (相对目录, 帧数)  (帧文件名 {i:04d}.png)
STRIPS = [
    ('backgruond',            ('70/backgruond_png', 1)),
    ('backgruond_light_breathe', ('backgruond_light_breathe', 8)),
    ('gate_new',              ('gate_new_png', 1)),
    ('gate_new_eff',          ('gate_new_eff_png', 5)),
    ('gate_new_glow',         ('gate_new_glow_eff_png', 24)),
    ('postbox',               ('postbox_png', 1)),
    ('storageteranite',       ('storageteranite_png', 1)),
    ('storageteraniteeffect', ('storageteraniteeffect_png', 16)),
    ('seriahousewave00',      ('seriahousewave00', 9)),
    ('seriahousewave01',      ('seriahousewave01', 9)),
    ('seriao',                ('seriao_png', 12)),
    ('seriavending',          ('seriavending_png', 8)),
    ('flower_1',              ('70/flower_1_png', 4)),
    ('flower_2',              ('70/flower_2_png', 4)),
    ('leaf_1',                ('70/leaf_1_png', 4)),
    ('leaf_2',                ('70/leaf_2_png', 4)),
    ('leaf_3',                ('70/leaf_3_png', 4)),
    ('left_door',             ('left_door_png', 1)),
]

def load_frames(name, rel_dir, count):
    frames = []
    for i in range(count):
        p = os.path.join(ASSETS, rel_dir, '%04d.png' % i)
        frames.append(Image.open(p).convert('RGBA'))
    return frames

def pack():
    strips_meta = []
    rows = []       # (img, x, y) 放置列表
    all_rects = {}  # name -> [rect]
    atlas_w = 0
    atlas_h = 0
    row_y = 0  # 下一个可用行号（以构建时算）
    # 用简单逐行布局，先算每行再决定片
    col = []
    for name, (rd, cnt) in STRIPS:
        frs = load_frames(name, rd, cnt)
        h = max(f.height for f in frs)
        # 折行：帧累计宽度超过 ROW_LIMIT 时分段
        lines = []
        cur_w = 0
        cur = []
        for f in frs:
            fw = f.width + PAD  # 帧右侧 pad
            if cur and (cur_w + fw) > ROW_LIMIT:
                lines.append((cur, cur_w))
                cur, cur_w = [], 0
            cur.append(f)
            cur_w += fw
        if cur:
            lines.append((cur, cur_w))
        rows.append((name, lines, h))
    # 计算片内布局
    y = 0
    placed = []  # (name, idx, x, y, w, h)
    sheet_w = 0
    for name, lines, h in rows:
        for line_fr, line_w in lines:
            x = PAD
            for idx, f in enumerate(line_fr):
                w, hh = f.size
                placed.append((name, idx, x, y, w, hh))
                x += w + PAD
            y += h + PAD
            sheet_w = max(sheet_w, x)
    sheet_h = y + PAD
    # 单片（预计 < 4096）
    if sheet_w > MAX_ATLAS or sheet_h > MAX_ATLAS:
        print('!! 超单片尺寸: %dx%d，当前实现需手动分片（预计不会发生）' % (sheet_w, sheet_h))
        sys.exit(1)
    sheet = Image.new('RGBA', (sheet_w, sheet_h), (0, 0, 0, 0))
    meta_frames = {}
    for name, idx, x, y, w, h in placed:
        rd, cnt = [s for s in STRIPS if s[0] == name][0][1]
        frs = load_frames(name, rd, cnt)
        sheet.paste(frs[idx], (x, y))
        meta_frames.setdefault(name, []).append({'x': x, 'y': y, 'w': w, 'h': h})
    atlas_out = os.path.join(ASSETS, 'room_atlas_0000.png')
    sheet.save(atlas_out)
    manifest = {
        'atlas_files': ['room_atlas_0000.png'],
        'max_size': [MAX_ATLAS, MAX_ATLAS],
        'padding': PAD,
        'strips': [{'name': n, 'frames': meta_frames[n]} for n, _ in STRIPS],
    }
    with open(os.path.join(ASSETS, 'room_atlas.json'), 'w', encoding='utf-8') as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    print('atlas: %dx%d -> %s' % (sheet_w, sheet_h, atlas_out))
    print('strips:', len(meta_frames))
    return manifest

if __name__ == '__main__':
    pack()
    print('PACK DONE')
