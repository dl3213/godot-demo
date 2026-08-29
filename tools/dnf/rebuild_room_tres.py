#!/usr/bin/env python3
"""重建 SeriasRoom 帧表 tres 引用 room_atlas_0000.png（AtlasTexture 内嵌），并生成单帧 tex_*.tres。
保留原帧序/duration/speed/loop；幂等。"""
import json
import os
import re

ASSETS = r'C:\Workspace\4dev\godot\godot-demo\main\scene\SeriasRoom\assets'

# 帧表文件 -> manifest 素材名
TABLES = {
    'backgruond_light_breathe_frames.tres': 'backgruond_light_breathe',
    'gate_new_eff_frames.tres': 'gate_new_eff',
    'gate_new_glow_frames.tres': 'gate_new_glow',
    'seriavending_frames.tres': 'seriavending',
    'seriawave_frames.tres': 'seriahousewave00',
    'seriawave01_frames.tres': 'seriahousewave01',
    'seria_frames.tres': 'seriao',
    'storageteraniteeffect_frames.tres': 'storageteraniteeffect',
    '70/flower_1_v70_frames.tres': 'flower_1',
    '70/flower_2_v70_frames.tres': 'flower_2',
    '70/leaf_1_v70_frames.tres': 'leaf_1',
    '70/leaf_2_v70_frames.tres': 'leaf_2',
    '70/leaf_3_v70_frames.tres': 'leaf_3',
}
# 单帧 Sprite2D 素材 -> tex 输出名
SINGLES = {
    'backgruond': 'tex_backgruond',
    'left_door': 'tex_left_door',
    'gate_new': 'tex_gate_new',
    'postbox': 'tex_postbox',
    'storageteranite': 'tex_storageteranite',
}

with open(os.path.join(ASSETS, 'room_atlas.json'), encoding='utf-8') as f:
    manifest = json.load(f)
ATLAS_FN = manifest['atlas_files'][0]
FRAMES = {s['name']: s['frames'] for s in manifest['strips']}

REG = r'rect = Rect2\((\d+), (\d+), (\d+), (\d+)\)'


def gen_region(rects, i):
    r = rects[i]
    return 'Rect2(%d, %d, %d, %d)' % (r['x'], r['y'], r['w'], r['h'])


def load_table(path):
    txt = open(path, encoding='utf-8').read()
    # ext path 列表（按 id 1..N）
    exts = re.findall(r'\[ext_resource[^\]]*path="([^"]+)" id="(\d+)"\]', txt)
    exts.sort(key=lambda t: int(t[1]))
    ext_paths = [e[0] for e in exts]
    durations = re.findall(r'"duration": ([^,]+), "texture": ExtResource\("(\d+)"\)', txt)
    if not durations:
        durations = re.findall(r'"duration": ([^},]+)[^}]*?"texture": ExtResource\("(\d+)"\)', txt)
    frames_order = [int(d[1]) for d in durations]
    durations = [d[0].strip() for d in durations]
    loop_m = re.search(r'"loop": (\d+|true|false)', txt)
    loop = 'true' if loop_m.group(1) in ('1', 'true') else 'false'
    speed = re.search(r'"speed": ([\d.]+)', txt).group(1)
    name = re.search(r'"name": &?"([^"]+)"', txt).group(1)
    return ext_paths, frames_order, durations, loop, speed, name


def rebuild_table(rel):
    path = os.path.join(ASSETS, rel)
    ext_paths, order, durations, loop, speed, aname = load_table(path)
    strip = FRAMES[TABLES[rel]]
    # ext_paths[i] -> 帧名 0000..N（顺序即 material 顺序），record per id
    id_to_rect = {}
    for idx, ep in enumerate(ext_paths):
        base = os.path.basename(ep)          # 0000.png
        fi = int(base[:4])
        id_to_rect[idx + 1] = strip[fi]
    n = len(ext_paths)
    lines_fixed = []
    lines_fixed.append('[gd_resource type="SpriteFrames" load_steps=%d format=3]' % (n + 3))
    lines_fixed.append('[ext_resource type="Texture2D" path="res://main/scene/SeriasRoom/assets/%s" id="A"]' % ATLAS_FN)
    for i in range(1, n + 1):
        lines_fixed.append('[sub_resource type="AtlasTexture" id="at%d"]' % i)
        lines_fixed.append('atlas = ExtResource("A")')
        lines_fixed.append('region = Rect2(%d, %d, %d, %d)' % (id_to_rect[i]['x'], id_to_rect[i]['y'], id_to_rect[i]['w'], id_to_rect[i]['h']))
    lines_fixed.append('[resource]')
    # frames 按原序（ExtResource id 顺序）
    fl = ', '.join('{"duration": %s, "texture": SubResource("at%d")}' % (durations[k], order[k]) for k in range(n))
    lines_fixed.append('animations = [{')
    lines_fixed.append('"frames": [' + fl + '],')
    lines_fixed.append('"loop": %s,' % loop)
    lines_fixed.append('"name": "%s",' % aname)
    lines_fixed.append('"speed": %s' % speed)
    lines_fixed.append('}]')
    with open(path, 'w', encoding='utf-8', newline='') as f:
        f.write('\n'.join(lines_fixed) + '\n')
    print('rebuild: ' + rel)


def gen_single(name, out):
    r = FRAMES[name][0]
    p = os.path.join(ASSETS, out + '.tres')
    txt = ('[gd_resource type="AtlasTexture" load_steps=2 format=3]\n'
           '[ext_resource type="Texture2D" path="res://main/scene/SeriasRoom/assets/%s" id="1"]\n'
           '[resource]\n'
           'atlas = ExtResource("1")\n'
           'region = Rect2(%d, %d, %d, %d)\n' % (ATLAS_FN, r['x'], r['y'], r['w'], r['h']))
    with open(p, 'w', encoding='utf-8', newline='') as f:
        f.write(txt)
    print('single tex: ' + out + '.tres')


for t in TABLES:
    rebuild_table(t)
for s, o in SINGLES.items():
    gen_single(s, o)
print('REBUILD DONE')
