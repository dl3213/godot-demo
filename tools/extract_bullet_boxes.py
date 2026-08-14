#!/usr/bin/env python3
"""提取子弹 .ani 的 ATTACK_BOX → bullet_boxes.json（pack_bullets.gd 打包时注入 manifest）。

素材名 ↔ .ani 映射（子弹基础弹道动画；属性弹/技能弹无独立 .ani，无盒数据）：
  pistol        ← bulletpistol.ani
  bowgun        ← bulletbowgun.ani
  musket        ← bulletmusket.ani
  1_hand_dodge  ← downbullethandcannon.ani

.ani box 六元组 = (x1, y1, x2, y2, 附加, 附加)，前 4 个为判定矩形对角点
（DNF 子弹动画为"枪口朝左"画法，x1 > x2）。输出归一化为 {x, y, w, h}（x=min 最左）。

用法: python tools/extract_bullet_boxes.py
输出: C:/Workspace/4dev/godot/dnf-asset/Gunner_female/effect/bullet/bullet_boxes.json
"""
import json
import os
import struct

ANI_DIR = r'C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/gunner/effect/animation'
OUT = r'C:/Workspace/4dev/godot/dnf-asset/Gunner_female/effect/bullet/bullet_boxes.json'

# 素材名 → .ani 文件名
ANIM_MAP = {
    'pistol': 'bulletpistol.ani',
    'bowgun': 'bulletbowgun.ani',
    'musket': 'bulletmusket.ani',
    '1_hand_dodge': 'downbullethandcannon.ani',
}

NO_DATA_TYPES = {2, 4, 5, 6, 14, 15, 18, 19, 20, 21, 22, 17, 25}
GLOBAL_PARAM_LEN = {0: 1, 1: 1, 3: 2, 28: 2, 18: 15}


def parse_boxes(path):
    """返回每帧的盒列表 [[{x,y,w,h},...], ...]，只取 ATTACK_BOX(15)。"""
    data = open(path, 'rb').read()
    pos = 0
    total = len(data)

    def r16():
        nonlocal pos
        v = struct.unpack_from('<H', data, pos)[0]; pos += 2
        return v

    def r32():
        nonlocal pos
        v = struct.unpack_from('<i', data, pos)[0]; pos += 4
        return v

    def r16s():
        nonlocal pos
        v = struct.unpack_from('<h', data, pos)[0]; pos += 2
        return v

    def rstr():
        nonlocal pos
        n = r32()
        s = data[pos:pos + n].decode('ascii', errors='replace'); pos += n
        return s

    frames_count = r16()
    res_count = r16()
    for _ in range(res_count):
        rstr()
    params = r16()
    for _ in range(params):
        t = r16()
        pos += GLOBAL_PARAM_LEN.get(t, 0)

    frames = []
    for _ in range(frames_count):
        boxes = r16()
        frame_boxes = []
        for _ in range(boxes):
            bt = r16()
            vals = [r32() for _ in range(6)]
            if bt == 15:  # ATTACK_BOX
                x1, y1, x2, y2 = vals[0], vals[1], vals[2], vals[3]
                frame_boxes.append({
                    'x': min(x1, x2), 'y': min(y1, y2),
                    'w': abs(x1 - x2), 'h': abs(y1 - y2),
                })
        img_id = r16s()
        if img_id >= 0:
            r16()
        r32(); r32()  # image pos x/y
        prop_count = r16()
        for _ in range(prop_count):
            pt = r16()
            if pt in NO_DATA_TYPES:
                continue
            if pt in (0, 1, 10):
                pos += 1
            elif pt == 3:
                pos += 2
            elif pt == 7:
                pos += 8
            elif pt in (8, 9):
                pos += 4
            elif pt == 11:
                item = r16()
                pos += 3 if item == 5 else (4 if item == 6 else 0)
            elif pt == 12:
                pos += 4
            elif pt in (13, 24):
                pos += 2
            elif pt == 16:
                n = r32(); pos += n
            elif pt == 23:
                pos += 4
            elif pt == 26:
                pos += 4
            elif pt == 27:
                pos += 8
            else:
                raise RuntimeError(f'未知属性 {pt}')
        frames.append(frame_boxes)
    return frames


def main():
    result = {}
    for anim, ani_name in ANIM_MAP.items():
        path = os.path.join(ANI_DIR, ani_name)
        if not os.path.exists(path):
            print(f'[跳过] {anim}: {ani_name} 不存在')
            continue
        frames = parse_boxes(path)
        result[anim] = frames
        print(f'{anim}: {len(frames)} 帧, 盒数 {[len(f) for f in frames]}')
        for i, fb in enumerate(frames):
            for b in fb:
                print(f'   帧{i}: {b}')
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, 'w', encoding='utf-8') as f:
        json.dump(result, f, ensure_ascii=False, indent=1)
    print(f'写入: {OUT}')


if __name__ == '__main__':
    main()
