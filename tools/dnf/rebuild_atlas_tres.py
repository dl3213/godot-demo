#!/usr/bin/env python3
"""通用: 重建 assets 下帧表 tres 为 AtlasTexture 内嵌引用，并为 tscn 直接引用的单帧生成 tex_*.tres，
自动改写 tscn 的 ext_resource 路径。
用法: python rebuild_atlas_tres.py <assets目录> <tscn路径> [前缀]
"""
import json
import os
import re
import sys


def main(assets_dir, tscn_path, prefix):
    with open(os.path.join(assets_dir, '%s_atlas.json' % prefix), encoding='utf-8') as f:
        manifest = json.load(f)
    atlas_files = manifest['atlas_files']
    FRAMES = {s['name']: s['frames'] for s in manifest['strips']}
    atlas_rel = lambda idx: os.path.join(assets_dir, atlas_files[idx])

    tscn = open(tscn_path, encoding='utf-8').read()
    tres_paths = [t for t in re.findall(r'path="(res://[^"]+\.tres)"', tscn) if 'assets/' in t and 'tex_' not in t]
    # 收集 tscn 中 Texture2D 单帧引用
    refs = re.findall(r'\[ext_resource type="Texture2D"[^\]]*path="(res://main/scene/[^"]+_png/\d{4}\.png)"[^\]]*id="(\d+)"\]', tscn)

    # 1) 为每个单帧引用生成 tex_*.tres 并记替换表
    tex_by_rel = {}
    for rel, eid in refs:
        m = re.match(r'res://main/scene/Elvengard/assets/([^/]+)_png/(\d{4})\.png', rel)
        if not m:
            continue
        strip, frame = m.group(1), m.group(2)
        tex_name = 'tex_%s_%s' % (strip, frame)
        tex_path = os.path.join(assets_dir, tex_name + '.tres')
        if tex_name not in tex_by_rel:
            rec = FRAMES[strip][int(frame)]
            ai = rec.get('atlas', 0)
            txt = ('[gd_resource type="AtlasTexture" load_steps=2 format=3]\n'
                   '[ext_resource type="Texture2D" path="res://main/scene/Elvengard/assets/%s" id="1"]\n'
                   '[resource]\n'
                   'atlas = ExtResource("1")\n'
                   'region = Rect2(%d, %d, %d, %d)\n' %
                   (atlas_files[ai], rec['x'], rec['y'], rec['w'], rec['h']))
            with open(tex_path, 'w', encoding='utf-8', newline='') as f:
                f.write(txt)
            tex_by_rel[tex_name] = True
        new_rel = 'res://main/scene/Elvengard/assets/%s.tres' % tex_name
        tscn = tscn.replace(rel, new_rel)
    # 2) 重建帧表 tres（SpriteFrames -> AtlasTexture）
    for tres_rel in tres_paths:
        p = tres_rel.replace('res://', 'C:\\Workspace\\4dev\\godot\\godot-demo\\')
        if not os.path.exists(p):
            continue
        txt = open(p, encoding='utf-8').read()
        ext_paths = [e for e, _ in sorted(
            [(x, int(i)) for x, i in re.findall(r'path="([^"]+)" id="(\d+)"', txt)], key=lambda t: t[1])]
        # 确定素材名（从路径提取目录名）
        m = re.search(r'assets/([^/ ]+?)(?:_frames|_breathe_frames|_00|_)\.tres', txt)
        if not ext_paths:
            continue
        # 逐 ext 独立定位素材行（帧可来自不同 strip 目录）
        rows_meta = []
        for ep in ext_paths:
            mm = re.search(r'assets/([^/]+)_png/(\d{4})\.png', ep)
            if not mm:
                print('!! 无法解析: ' + ep)
                continue
            strip, frame = mm.group(1), int(mm.group(2))
            recs = FRAMES.get(strip)
            if recs is None:
                print('!! manifest 无素材: ' + strip)
                continue
            if frame >= len(recs):
                print('!! 帧越界 %s/%d' % (ep, len(recs)))
                continue
            rows_meta.append(recs[frame])
        if not rows_meta:
            continue
        print('rebuild %s: ext=%d' % (os.path.basename(tres_rel), len(rows_meta)))
        durations = re.findall(r'"duration": ([^,]+), "texture": ExtResource\("(\d+)"\)', txt)
        order = [int(d[1]) for d in durations]
        if not order:
            dur_line = re.findall(r'"duration": ([^,\n]+)', txt)
            order = list(range(1, len(dur_line) + 1))
            durations = [(d, str(i + 1)) for i, d in enumerate(dur_line)]
        n = len(rows_meta)
        lines = ['[gd_resource type="SpriteFrames" load_steps=%d format=3]' % (n + 3)]
        # 可能多片：收集本表用到的 atlas 索引
        used_atlas = sorted({r.get('atlas', 0) for r in rows_meta})
        for ai in used_atlas:
            lines.append('[ext_resource type="Texture2D" path="res://main/scene/Elvengard/assets/%s" id="A%d"]' % (atlas_files[ai], ai))
        for i, rec in enumerate(rows_meta):
            ai = rec.get('atlas', 0)
            lines.append('[sub_resource type="AtlasTexture" id="at%d"]' % (i + 1))
            lines.append('atlas = ExtResource("A%d")' % ai)
            lines.append('region = Rect2(%d, %d, %d, %d)' % (rec['x'], rec['y'], rec['w'], rec['h']))
        lines.append('[resource]')
        fl = ', '.join('{"duration": %s, "texture": SubResource("at%d")}' % (durations[k][0], order[k]) for k in range(len(order)))
        loop = re.search(r'"loop": (\d+|true|false)', txt)
        lines.append('animations = [{')
        lines.append('"frames": [' + fl + '],')
        lines.append('"loop": %s,' % ('true' if loop.group(1) in ('1', 'true') else 'false'))
        nm = re.search(r'"name": &?"([^"]+)"', txt)
        lines.append('"name": "%s",' % nm.group(1))
        sp = re.search(r'"speed": ([\d.]+)', txt)
        lines.append('"speed": %s' % sp.group(1))
        lines.append('}]')
        with open(p, 'w', encoding='utf-8', newline='') as f:
            f.write('\n'.join(lines) + '\n')
        print('tres rebuilt: ' + os.path.basename(p))
    with open(tscn_path, 'w', encoding='utf-8', newline='') as f:
        f.write(tscn)
    print('tscn written; tex gen=%d' % len(tex_by_rel))


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2], sys.argv[3])
